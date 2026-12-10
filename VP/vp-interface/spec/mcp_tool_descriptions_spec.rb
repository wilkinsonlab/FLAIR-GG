# frozen_string_literal: false

require_relative 'spec_helper'

# Tool descriptions are what the calling LLM reads, so their content is
# behaviour, not documentation.
RSpec.describe 'MCP tool descriptions' do
  base = McpTools::RawServiceTypeCall::REFERENCE_NOTEBOOK_BASE_URL

  {
    McpTools::IucnEndangermentStatus => 'iucn_categorization.ipynb',
    McpTools::SpeciesLocation => 'coordinates_by_species.ipynb'
  }.each do |tool, notebook|
    it "gives #{tool::NAME} the full raw URL of its reference notebook, not just the filename" do
      expect(tool::DESCRIPTION).to include("#{base}#{notebook}")
    end
  end

  it 'keeps the shared notebook hint generic, deferring to each tool\'s own description' do
    hint = McpTools::RawServiceTypeCall::REFERENCE_NOTEBOOK_HINT
    expect(hint).to include("except where this tool's description")
    # Wording that once told every agent to copy the notebook's processing
    # (including a coordinate parser that misplaces points) and described
    # every tool's output as raw, which species_location's is not.
    expect(hint).not_to include('replicate')
    expect(hint).not_to include('only raw provider data')
  end

  it 'tells species_location callers to use the converted coordinates, not the notebook parser' do
    expect(McpTools::SpeciesLocation::DESCRIPTION).to include('use these fields instead of reproducing it')
  end

  # A fallback offered to the user after an empty search, not a step before
  # every search: chaining only when the user wants it (Mark Wilkinson,
  # 2026-12-09), and banks may hold names that WFO lists as synonyms.
  it 'has species_location offer a WFO lookup after an empty search, only with the user\'s consent' do
    description = McpTools::SpeciesLocation::DESCRIPTION
    expect(description).to include('If no bank returns any rows')
    expect(description).to include('offer to look up its World Flora Online accepted name with wfo_name_match')
    expect(description).to include('do not call wfo_name_match on your own')
  end

  # Scoped to "WFO IDs are required" so the agent doesn't call it whenever
  # a plant name appears (Mark Wilkinson's requirement, 2026-12-09).
  it 'limits wfo_name_match to when WFO taxon IDs are required, and says when not to call it' do
    description = McpTools::WfoNameMatch::DESCRIPTION
    # The first line is all an agent sees when it searches its tool list
    # (Hermes tool search), so the trigger rule has to be in it.
    first_line = description.lines.first.strip
    expect(first_line).to include('World Flora Online (WFO) taxon IDs')
    expect(first_line).to include('Use only when WFO IDs are required')
    expect(first_line.length).to be <= 140
    expect(description).to include('Use this tool only when WFO taxon IDs are required')
    expect(description).to include('Do not call it merely because a plant name appears')
  end

  it 'tells wfo_name_match callers that alternatives are for the user to choose, and not to chain tools' do
    description = McpTools::WfoNameMatch::DESCRIPTION
    expect(description).to include('only low-confidence possibilities, not matches')
    expect(description).to include('let the user decide')
    expect(description).to include('Do not pass the results to another tool unless the user asks')
  end

  # Santiago's question (BGV curator, 2026-12-10): when to go and collect.
  it 'limits collection_timing to timing questions, in its first line' do
    first_line = McpTools::CollectionTiming::DESCRIPTION.lines.first.strip
    expect(first_line).to include('flowering, fruiting and seed records, with coordinates')
    expect(first_line).to include('Use only to plan collecting trips')
    expect(first_line.length).to be <= 140
  end

  it 'tells collection_timing callers how to weigh the rows and not to chain tools' do
    description = McpTools::CollectionTiming::DESCRIPTION
    expect(description).to include('shaped by when collecting trips happened to be scheduled')
    expect(description).to include('(iNaturalist\'s own are not counted twice)')
    expect(description).to include('say when they are small or come from a wider area')
    expect(description).to include('chart_url is a picture of all the rows')
    expect(description).to include('do not pass the results to another tool unless asked')
    expect(description).to include('Give the user these links and the key; do not download them')
    expect(description).to include('Write it out in full as plain text, labelled "Notebook key"')
  end
end
