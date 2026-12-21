# frozen_string_literal: true

require 'spec_helper'

# _() returns html_safe text, so whatever it substitutes in must already be
# safe: a commenter's name or a search term has to arrive escaped.
RSpec.describe Localization do
  include ActionView::Helpers::UrlHelper

  it 'escapes plain-text arguments before marking the result safe' do
    out = described_class._('Search results for “%s”', '<script>alert(1)</script>')
    expect(out).to eq('Search results for “&lt;script&gt;alert(1)&lt;/script&gt;”')
    expect(out).to be_html_safe
  end

  it 'keeps markup in the message itself and in arguments already marked safe' do
    out = described_class._('This comment by <strong>%s</strong>, %s?', 'Ann & Bob', link_to('Mark as Ham', '/ham'))
    expect(out).to eq('This comment by <strong>Ann &amp; Bob</strong>, <a href="/ham">Mark as Ham</a>?')
  end

  it 'still formats numbers' do
    expect(described_class._('Deleted %d item(s)', 3)).to eq('Deleted 3 item(s)')
  end
end
