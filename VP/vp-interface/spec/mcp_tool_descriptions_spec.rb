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
end
