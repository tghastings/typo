# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Search sidebar', type: :request do
  before do
    create(:blog)
    SearchSidebar.create!(active_position: 0, blog_id: Blog.default.id, config: SearchSidebar.new.config)
    create(:article, published: true)
  end

  it 'shows the search form its title labels, not just the title' do
    get '/'
    html = Nokogiri::HTML(response.body)
    expect(html.at_css('form#sform[method="get"] input#q[name="q"]')).to be_present
    expect(html.at_css('label[for="q"]')).to be_present
  end
end
