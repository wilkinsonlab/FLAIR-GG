require_relative 'chart'

module McpTools
  module Timing
    # The quick answer, one sentence per area, worked out here rather than
    # left to the agent: "Albacete: flowering mainly Apr-May (peak May, 54
    # records); bank seed collections mainly Jul-Aug (May-Aug, 14
    # collections, 1995-2010)."
    #
    # Flowering uses iNaturalist observations plus herbarium specimens
    # (flower-tagged photos are a subset of the observations, so they are
    # not added again). Seed uses the banks' collecting dates; without
    # them, GBIF seed samples and iNaturalist fruit tags.
    module Summary
      MAIN_SHARE = 0.5 # a month is "main" if it has at least half the peak
      FEW = 10

      module_function

      # @param area [Hash] {area:, wider:, rows: {key => row}}
      # @return [String]
      def sentence(species, area)
        rows = area[:rows]
        prefix = area[:wider] ? "#{area[:area]} (wider area, for comparison)" : area[:area]
        "#{species} in #{prefix}: #{flowering(rows)}; #{seed(rows)}."
      end

      def flowering(rows)
        months = sum(rows, :inat_observations, :gbif_herbarium)
        return 'no dated flowering records' unless months&.sum&.positive?

        "flowering mainly #{season(months)} (#{count(months, 'record')}#{few(months)})"
      end

      def seed(rows)
        bank = usable(rows[:bank_seed_collections])
        return "FLAIR-GG bank seed collections #{seed_season(bank)}" if bank && bank[:months].sum.positive?

        other = sum(rows, :gbif_seed_samples, :inat_fruiting)
        return 'no dated seed collections or fruit records (seed usually ripens some weeks after flowering)' \
          unless other&.sum&.positive?

        'no FLAIR-GG bank collections dated here; other seed evidence (GBIF seed samples, iNaturalist fruit ' \
          "photos) mainly #{season(other)} (#{count(other, 'record')}#{few(other)})"
      end

      def seed_season(bank)
        months = bank[:months]
        years = Array(bank[:collections]).filter_map { |c| c[:date].to_s[0, 4][/\A\d{4}\z/] }.minmax
        span = years.first ? ", #{years.uniq.join('-')}" : ''
        "mainly #{season(months)} (#{range(months)}, #{count(months, 'collection')}#{span}#{few(months)})"
      end

      # "Apr-May, peak May"
      def season(months)
        peak = months.max
        main = months.each_index.select { |i| months[i] >= peak * MAIN_SHARE }
        peaks = months.each_index.select { |i| months[i] == peak }.map { |i| Chart::MONTHS[i] }
        "#{span(main.first, main.last)}, peak #{peaks.join('/')}"
      end

      def range(months)
        used = months.each_index.select { |i| months[i].positive? }
        span(used.first, used.last)
      end

      def span(first, last)
        first == last ? Chart::MONTHS[first] : "#{Chart::MONTHS[first]}-#{Chart::MONTHS[last]}"
      end

      def sum(rows, *keys)
        found = keys.filter_map { |k| usable(rows[k]) }
        return nil if found.empty?

        found.map { |r| r[:months] }.transpose.map(&:sum)
      end

      def usable(row)
        row.is_a?(Hash) && row[:months] ? row : nil
      end

      def count(months, noun)
        n = months.sum
        "#{n} #{noun}#{'s' unless n == 1}"
      end

      def few(months)
        months.sum < FEW ? ', few' : ''
      end
    end
  end
end
