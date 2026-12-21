require 'json'
require 'rest-client'

module McpTools
  # MCP tool: maps plant names (or WFO IDs) to World Flora Online, so a
  # user arriving with their own list of taxa can find the names FLAIR-GG's
  # banks use.
  #
  # Uses WFO's own GraphQL API (+taxonNameMatch+, +taxonNameById+) rather
  # than TNRS, which Alberto's original BGV/Driada mapping notebooks
  # (UPM-Germplasm-Bank/Mappings, Jupyter Notebooks/BGV_transformation.ipynb)
  # call: TNRS serves a 2023-06 WFO snapshot and, for example, "corrects"
  # Narcissus bujei to N. bugei, which the banks don't use. WFO's API
  # serves the current classification and takes many names per request
  # (GraphQL aliases), so a whole list costs one or two HTTP calls.
  #
  # WFO's own homonym/genus fallbacks are deliberately left off: with them
  # on, "Quercus ilex" (two authors) silently becomes the genus Quercus.
  # Instead, when WFO returns candidates rather than a match, {best_guess}
  # ranks them here and every other candidate is reported as a
  # low-confidence alternative for the user to choose from.
  class WfoNameMatch
    NAME = 'wfo_name_match'.freeze

    ENDPOINT = 'https://list.worldfloraonline.org/gql.php'.freeze

    # The same product name and project URL as the Germplasm.NET MCP server's
    # copy of this tool, so one rule on WFO's side lets both through.
    USER_AGENT = 'germplasm-net-mcp (+https://github.com/wilkinsonlab/germplasm.net; FLAIR-GG VP)'.freeze

    MAX_NAMES = 200
    BATCH_SIZE = 50
    MAX_ALTERNATIVES = 5

    # At most this many extra requests per call when WFO rejects a batch,
    # so one call never sends WFO more than 4 + 20 requests.
    RETRY_REQUESTS = 20

    # WFO's fuzzy matching allowance for name parts (edit distance).
    FUZZY_NAME_PARTS = 3

    # Most specific to least; candidates are ranked by this after spelling.
    ROLE_PREFERENCE = %w[accepted synonym unplaced].freeze

    RANK_MARKERS = %w[subsp. ssp. subsp ssp var. var subvar. f. fo. forma subf. nothosubsp. nothovar. × x].freeze
    INDETERMINATE = /\s+(sp|spp|spec|indet)\.?\s*\z/i
    UNCERTAIN = /\s(cf|aff)\.?(?=\s)/i
    HYBRID_SIGN = /\s[x×]\s?(?=[a-z])/
    WFO_ID = /\bwfo-\d{10}\b/i

    DESCRIPTION = <<~DESCRIPTION.freeze
      Gets World Flora Online (WFO) taxon IDs for a list of plant scientific names. Use only when WFO IDs are required.

      Returns one best-guess WFO ID and accepted WFO name per input, plus low-confidence alternatives where WFO is unsure. Use this tool only when WFO taxon IDs are required: the user asks for WFO IDs or a mapping to WFO, or brings a list of plant names from another source (another database, an old checklist, a different taxonomy) that must be converted to WFO taxonomy before it can be used with FLAIR-GG. Do not call it merely because a plant name appears in a question, to check spelling, or as a routine step before other FLAIR-GG tools: they take plain scientific names and need no WFO ID.

      Send the whole list in one call. A WFO ID (wfo-0000291202) or WFO URI is looked up directly and returns its name and accepted name. Only scientific names and WFO IDs are understood: other identifiers (GBIF keys, NCBI taxids, IPNI IDs) are not.

      Returns {"source", "classification", "results": [...]}, one result per input, in input order. Each result has:
      - input: what was sent.
      - confidence: high (WFO matched it exactly, or every candidate leads to the same accepted taxon), medium (WFO corrected the spelling, or several WFO names share this spelling and the accepted one was chosen), low (no WFO match; the closest-looking candidate was chosen), none (nothing found).
      - note: why, in plain words. Pass it on to the user whenever confidence is not high.
      - best_guess: {wfo_id, uri, name, name_with_authors, rank, role, accepted}. role is accepted, synonym or unplaced. accepted is the currently accepted WFO name for this taxon ({wfo_id, uri, name, name_with_authors, rank}), the same as best_guess itself when role is accepted, null when WFO places it nowhere. null when confidence is none.
      - low_confidence_alternatives: other WFO names the input may have meant, same shape as best_guess. These are only low-confidence possibilities, not matches: never treat one as the answer on your own. Show them to the user when confidence is medium or low and let the user decide which, if any, is meant.

      Report the mapping back as a table (input, WFO name, accepted name, confidence) and stop. Do not pass the results to another tool unless the user asks. If the user then wants to search FLAIR-GG, the accepted name without authors (best_guess.accepted.name) is the name to search for; if that finds nothing, the matched name (best_guess.name) is worth trying, since a bank may hold the taxon under a synonym.
    DESCRIPTION

    INPUT_SCHEMA = {
      type: 'object',
      properties: {
        names: {
          type: 'array',
          items: { type: 'string' },
          minItems: 1,
          maxItems: MAX_NAMES,
          description: 'Plant scientific names, with or without authors, or WFO IDs/URIs, ' \
                       "one per item, up to #{MAX_NAMES}. " \
                       'e.g. ["Quercus ilex L.", "Narcisus bujei", "Lavandula sp.", "wfo-0000291202"]'
        }
      },
      required: ['names']
    }.freeze

    NAME_FIELDS = 'id stableUri fullNameStringPlain fullNameStringNoAuthorsPlain rank role'.freeze

    FRAGMENT = <<~GRAPHQL.freeze
      fragment N on TaxonName {
        #{NAME_FIELDS}
        currentPreferredUsage { id hasName { #{NAME_FIELDS} } }
      }
    GRAPHQL

    # Runs the tool.
    #
    # @param arguments [Hash] must contain a non-empty +names+ array of strings
    # @return [Array<Hash>] MCP +content+ array, a single +text+ block whose
    #   text is a JSON object (see {DESCRIPTION})
    # @raise [ArgumentError] if +names+ is missing, empty or too long
    # @raise [Unavailable] if WFO does not answer or refuses the request
    def self.call(arguments)
      inputs = Array(arguments['names']).map { |n| n.to_s.strip }
      raise ArgumentError, 'names is required: a list of plant names or WFO IDs' if inputs.empty?
      raise ArgumentError, "at most #{MAX_NAMES} names per call; split the list" if inputs.size > MAX_NAMES

      map_names(inputs)
    end

    def self.map_names(inputs)
      classification = nil
      retries = { left: RETRY_REQUESTS }
      results = inputs.each_slice(BATCH_SIZE).flat_map do |batch|
        lookup(batch, retries).zip(batch).map do |response, input|
          classification ||= classification_from(response)
          interpret(input, response)
        end
      end
      reply(classification, results)
    rescue StandardError => e
      raise unless down?(e)

      raise unavailable(e)
    end

    def self.unavailable(error)
      status = error.respond_to?(:http_code) && error.http_code ? "HTTP #{error.http_code}" : error.class.name
      Unavailable.new("World Flora Online is not answering properly (#{status}). Try again later; " \
                      'do not guess WFO IDs.')
    end

    def self.reply(classification, results)
      [{ type: 'text', text: {
        source: 'World Flora Online Plant List API (list.worldfloraonline.org)',
        classification: classification,
        results: results
      }.to_json }]
    end

    # One response per input in +batch+, in order. Blank inputs are never
    # sent: an empty name makes WFO's server fail the whole request.
    def self.lookup(batch, retries)
      sendable = batch.reject(&:empty?)
      responses = sendable.empty? ? [] : query_with_fallback(sendable, retries)
      batch.map { |input| input.empty? ? { 'blank' => true } : responses.shift }
    end

    # If WFO rejects a whole batch (it answers some inputs with an HTML
    # error page rather than JSON), asks again in halves, halving only the
    # parts WFO rejects, so one bad name in 50 costs about 12 requests and
    # only its own result. The extra requests come out of +retries+, shared
    # by the whole call; when it runs out, the names not yet answered are
    # marked unchecked rather than sent again. No answer, or an HTTP error
    # status (a refusal such as Cloudflare's 403 challenge, or a 5xx), means
    # WFO is down for every name, so that is raised at once, never retried.
    def self.query_with_fallback(names, retries)
      query_batch(names)
    rescue StandardError => e
      raise if names.size == 1 || down?(e)

      retry_in_halves(names, retries)
    end

    def self.retry_in_halves(names, retries)
      names.each_slice((names.size + 1) / 2).flat_map do |half|
        next half.map { { 'unchecked' => true } } unless retries[:left].positive?

        retries[:left] -= 1
        begin
          query_batch(half)
        rescue StandardError => e
          raise if down?(e)
          next retry_in_halves(half, retries) if half.size > 1

          [{ 'error' => "WFO's server failed on this name (#{e.class})" }]
        end
      end
    end

    def self.down?(error)
      case error
      when RestClient::Exceptions::Timeout, SocketError, SystemCallError then true
      when RestClient::ExceptionWithResponse then error.http_code.to_i >= 400
      else false
      end
    end

    # Raised when WFO does not answer, or refuses the request, so the agent
    # is told the source is down rather than that every name is unknown.
    class Unavailable < StandardError; end

    # Queries WFO for one batch in a single GraphQL request, one aliased
    # field per input, passing every input as a variable so nothing has to
    # be escaped into the query text.
    #
    # @return [Array] one entry per input: the alias's data, or
    #   +{error: message}+ when WFO reported an error for that alias only
    def self.query_batch(batch)
      requests = batch.map { |input| request_for(input) }
      declarations = requests.each_index.map { |i| "$v#{i}: String" }.join(', ')
      fields = requests.each_with_index.map { |(kind, _), i| graphql_field(kind, i) }.join(' ')
      variables = requests.each_with_index.to_h { |(_, value), i| ["v#{i}", value] }
      body = post_graphql(query: "query(#{declarations}) { #{fields} }\n#{FRAGMENT}", variables: variables)
      per_input(body, requests.map(&:first))
    end

    # Splits a GraphQL response back into one entry per input, in order.
    def self.per_input(body, kinds)
      alias_errors = Array(body['errors']).to_h { |e| [Array(e['path']).first, e['message']] }
      data = body['data'] or raise "WFO API returned no data: #{alias_errors.values.first || body.to_s[0, 200]}"
      kinds.each_with_index.map do |kind, i|
        error = alias_errors["n#{i}"]
        error ? { 'error' => error } : { 'kind' => kind, 'data' => data["n#{i}"] }
      end
    end

    def self.graphql_field(kind, index)
      return "n#{index}: taxonNameById(nameId: $v#{index}) { ...N }" if kind == :id

      "n#{index}: taxonNameMatch(inputString: $v#{index}, fuzzyNameParts: #{FUZZY_NAME_PARTS}) " \
        '{ match { ...N } candidates { ...N } error errorMessage }'
    end

    def self.post_graphql(query:, variables:)
      response = RestClient::Request.execute(
        method: :post, url: ENDPOINT, timeout: 60,
        payload: { query: query, variables: variables }.to_json,
        headers: { content_type: :json, accept: :json, user_agent: USER_AGENT }
      )
      JSON.parse(response.body)
    end

    # [:id, "wfo-..."] for a WFO ID/URI, else [:name, cleaned name].
    def self.request_for(input)
      id = input[WFO_ID]
      id ? [:id, id.downcase] : [:name, clean_name(input)]
    end

    # Rewrites what WFO's parser would misread: trailing "sp." ("Lavandula
    # sp." is the genus) and "cf."/"aff." (an uncertain identification of
    # the named species) are dropped, and a hybrid sign typed as a letter
    # ("Mentha x piperita") or without its space ("Mentha ×piperita")
    # becomes "Mentha × piperita", the only form WFO matches.
    def self.clean_name(input)
      input.sub(INDETERMINATE, '').gsub(UNCERTAIN, '').gsub(HYBRID_SIGN, ' × ').squeeze(' ').strip
    end

    # The WFO classification release ("2026-06"), read from any accepted
    # taxon concept ID ("wfo-0000291202-2026-06") in a response.
    def self.classification_from(response)
      data = response['data'] or return nil
      names = data.key?('match') ? [data['match'], *data['candidates']] : [data]
      names.compact.each do |n|
        release = n.dig('currentPreferredUsage', 'id').to_s[/-(\d{4}-\d{2})\z/, 1]
        return release if release
      end
      nil
    end

    UNCHECKED = 'Not checked: WFO failed on a group of names that included this one, and was not asked again, ' \
                'to spare its server. Try this name again on its own.'.freeze

    def self.interpret(input, response)
      return result(input, 'none', 'Empty input.') if response['blank']
      return result(input, 'none', UNCHECKED) if response['unchecked']
      return result(input, 'none', "WFO reported an error for this name: #{response['error']}") if response['error']

      response['kind'] == :id ? interpret_id(input, response['data']) : interpret_name(input, response['data'])
    end

    def self.interpret_id(input, data)
      return result(input, 'none', 'No WFO name has this ID.') unless data

      result(input, 'high', 'Looked up directly by WFO ID.', best: data)
    end

    def self.interpret_name(input, data)
      return result(input, 'none', 'WFO returned nothing for this name.') unless data
      return result(input, 'none', "WFO could not parse this name: #{data['errorMessage']}") if data['error']

      notes = input_notes(input)
      match = data['match']
      candidates = Array(data['candidates']).reject { |c| c['role'] == 'deprecated' }
      if match
        matched_with_spelling(input, match, candidates, notes)
      elsif candidates.any?
        best_guess(input, candidates, notes)
      else
        result(input, 'none', (notes + ['No WFO name matches or resembles this.']).join(' '))
      end
    end

    def self.matched_with_spelling(input, match, candidates, notes)
      others = candidates.reject { |c| c['id'] == match['id'] }
      if same_spelling?(input, match)
        return result(input, 'high', (notes + ['Exact WFO match.']).join(' '), best: match, alternatives: others)
      end

      note = "WFO corrected the spelling to #{match['fullNameStringNoAuthorsPlain']}; check this is the taxon meant."
      result(input, 'medium', (notes + [note]).join(' '), best: match, alternatives: others)
    end

    # No exact WFO match. Candidates spelled exactly like the input
    # (homonyms with different authors, or one name under several authors)
    # beat look-alikes; among equals, accepted beats synonym beats unplaced,
    # and otherwise WFO's own order (closest-looking first) is kept.
    def self.best_guess(input, candidates, notes)
      exact = candidates.select { |c| same_spelling?(input, c) }
      return exact_spelling_guess(input, exact, candidates - exact, notes) if exact.any?

      best = candidates.first
      note = "No WFO name matches this; #{best['fullNameStringPlain']} is the closest-looking. " \
             'Treat it as a guess and confirm with the user.'
      result(input, 'low', (notes + [note]).join(' '), best: best, alternatives: candidates.drop(1))
    end

    # Several WFO names spelled like the input. High confidence when they
    # all lead to one accepted taxon (the choice of author doesn't change
    # the answer), medium when they are different taxa.
    def self.exact_spelling_guess(input, exact, lookalikes, notes)
      ranked = exact.each_with_index.sort_by { |c, i| [role_rank(c), i] }.map(&:first)
      best = ranked.first
      others = ranked.drop(1) + lookalikes
      accepted_ids = exact.map { |c| accepted_of(c)&.dig('id') }.uniq
      if accepted_ids.size == 1 && accepted_ids.first
        note = "#{exact.size} WFO names have this spelling (different authors), all of the same accepted taxon."
        return result(input, 'high', (notes + [note]).join(' '), best: best, alternatives: others)
      end

      note = "#{exact.size} different WFO taxa have this spelling (different authors). " \
             "Chose #{best['fullNameStringPlain']} (#{best['role']}); " \
             'giving the authors would settle it.'
      result(input, 'medium', (notes + [note]).join(' '), best: best, alternatives: others)
    end

    def self.input_notes(input)
      notes = []
      notes << 'Input is genus-level (sp./spp.), so it maps to a genus.' if input.match?(INDETERMINATE)
      notes << 'Input marks an uncertain identification (cf./aff.); the marker was ignored.' if input.match?(UNCERTAIN)
      notes
    end

    # True when the input is the candidate's name, ignoring case and rank
    # markers ("subsp.", "var."), optionally followed by authors. A further
    # all-lowercase word after the name is another epithet, not an author
    # ("Quercus ilex balota" is not "Quercus ilex").
    def self.same_spelling?(input, candidate)
      name_words = words(candidate['fullNameStringNoAuthorsPlain'])
      input_words = words(clean_name(input))
      return false if name_words.empty?
      return false unless input_words.first(name_words.size).map(&:downcase) == name_words.map(&:downcase)

      !input_words[name_words.size].to_s.match?(/\A[a-z][a-z-]*\z/)
    end

    def self.words(text)
      text.to_s.split.reject { |w| RANK_MARKERS.include?(w.downcase) }
    end

    def self.role_rank(candidate)
      ROLE_PREFERENCE.index(candidate['role']) || ROLE_PREFERENCE.size
    end

    def self.accepted_of(name)
      name['role'] == 'accepted' ? name : name.dig('currentPreferredUsage', 'hasName')
    end

    def self.result(input, confidence, note, best: nil, alternatives: [])
      {
        input: input,
        confidence: confidence,
        note: note,
        best_guess: best && summarize(best, with_accepted: true),
        low_confidence_alternatives: alternatives.first(MAX_ALTERNATIVES).map { |a| summarize(a, with_accepted: true) }
      }
    end

    def self.summarize(name, with_accepted: false)
      summary = {
        wfo_id: name['id'],
        uri: name['stableUri'],
        name: name['fullNameStringNoAuthorsPlain'],
        name_with_authors: name['fullNameStringPlain'],
        rank: name['rank']
      }
      return summary unless with_accepted

      accepted = accepted_of(name)
      summary.merge(role: name['role'], accepted: accepted && summarize(accepted))
    end

    private_class_method :map_names, :lookup, :reply, :unavailable, :query_with_fallback, :retry_in_halves, :down?,
                         :query_batch, :graphql_field, :post_graphql, :per_input, :request_for,
                         :clean_name, :classification_from, :interpret, :interpret_id, :interpret_name,
                         :matched_with_spelling, :best_guess, :exact_spelling_guess, :input_notes,
                         :same_spelling?, :words, :role_rank, :accepted_of, :result, :summarize
  end
end
