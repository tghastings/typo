# frozen_string_literal: true

require 'spec_helper'

describe 'Book citations without an Amazon Associates account' do
  let(:isbn) { '0596516177' }
  let(:filter) { Typo::Textfilter::Amazon }

  # The macro reads link settings off the sidebar row; with no row present it
  # must still produce a working link.
  def build_sidebar(config)
    Sidebar.create!(type: 'AmazonSidebar', active_position: 1, config: config)
  end

  describe AmazonSidebar do
    it 'defaults to no associate id' do
      expect(described_class.new.associate_id).to eq('')
    end

    it 'defaults to linking at Amazon' do
      expect(described_class.new.link_target).to eq('amazon')
    end

    it 'does not ship a third-party associate tag as its default' do
      expect(described_class.new.associate_id).not_to include('justasummary')
    end

    it 'resolves a cover for a cited ISBN' do
      expect(described_class.new.cover_urls_for(isbn).first).to include('covers.openlibrary.org')
    end

    it 'emits an untagged link when no associate id is configured' do
      expect(described_class.new.link_url_for(isbn)).not_to include('tag=')
    end

    it 'honours a configured link target' do
      sidebar = described_class.new
      sidebar.link_target = 'openlibrary'
      expect(sidebar.link_url_for(isbn)).to start_with('https://openlibrary.org/isbn/')
    end

    it 'returns no link when the target is none' do
      sidebar = described_class.new
      sidebar.link_target = 'none'
      expect(sidebar.link_url_for(isbn)).to be_nil
    end
  end

  describe 'the amazon text filter macro' do
    it 'accepts an isbn attribute' do
      html = filter.macrofilter(nil, nil, { 'isbn' => isbn }, {}, '')
      expect(html).to include("https://www.amazon.com/dp/#{isbn}")
    end

    it 'still accepts asin as a synonym so existing posts keep working' do
      html = filter.macrofilter(nil, nil, { 'asin' => isbn }, {}, '')
      expect(html).to include("https://www.amazon.com/dp/#{isbn}")
    end

    it 'normalises a hyphenated ISBN-13 to the ISBN-10 Amazon expects' do
      html = filter.macrofilter(nil, nil, { 'isbn' => '978-0-596-51617-8' }, {}, '')
      expect(html).to include("https://www.amazon.com/dp/#{isbn}")
    end

    it 'emits no affiliate tag when no sidebar is configured' do
      html = filter.macrofilter(nil, nil, { 'isbn' => isbn }, {}, '')
      expect(html).not_to include('tag=')
    end

    it 'never emits the old hardcoded third-party tag' do
      html = filter.macrofilter(nil, nil, { 'isbn' => isbn }, {}, '')
      expect(html).not_to include('justasummary')
    end

    it 'uses the associate id from the sidebar when one is configured' do
      build_sidebar('associate_id' => 'mytag-20', 'link_target' => 'amazon')
      html = filter.macrofilter(nil, nil, { 'isbn' => isbn }, {}, '')
      expect(html).to include('tag=mytag-20')
    end

    it 'follows the sidebar link target' do
      build_sidebar('associate_id' => '', 'link_target' => 'bookshop')
      html = filter.macrofilter(nil, nil, { 'isbn' => isbn }, {}, '')
      expect(html).to include("https://bookshop.org/book/#{isbn}")
    end

    it 'renders plain text with no anchor when the target is none' do
      build_sidebar('associate_id' => '', 'link_target' => 'none')
      html = filter.macrofilter(nil, nil, { 'isbn' => isbn, 'title' => 'TRPL' }, {}, '')
      expect(html).to eq('TRPL')
      expect(html).not_to include('<a')
    end

    it 'records the citation on the whiteboard for the sidebar to pick up' do
      article = Article.new
      filter.macrofilter(nil, article, { 'isbn' => isbn, 'title' => 'TRPL' }, {}, '')
      expect(article.whiteboard[:amazon_products][isbn]).to eq(title: 'TRPL')
    end

    it 'keys an ISBN-13 citation by its ISBN-10 so it matches the link it emits' do
      article = Article.new
      filter.macrofilter(nil, article, { 'isbn' => '9780596516178', 'title' => 'TRPL' }, {}, '')
      expect(article.whiteboard[:amazon_products].keys).to eq([isbn])
    end

    it 'returns the wrapped text unchanged when no identifier is given' do
      expect(filter.macrofilter(nil, nil, {}, {}, 'nothing to cite')).to eq('nothing to cite')
    end

    it 'prefers wrapped text over the title as the link label' do
      html = filter.macrofilter(nil, nil, { 'isbn' => isbn, 'title' => 'TRPL' }, {}, 'this book')
      expect(html).to include('>this book</a>')
    end

    it 'falls back to the title when no text is wrapped' do
      html = filter.macrofilter(nil, nil, { 'isbn' => isbn, 'title' => 'TRPL' }, {}, '')
      expect(html).to include('>TRPL</a>')
    end
  end

  describe 'automatic detection of Amazon URLs in body text' do
    it 'records an ASIN found in a plain Amazon URL' do
      article = Article.new
      filter.filtertext(nil, article, "See https://www.amazon.com/dp/#{isbn} for details", {})
      expect(article.whiteboard[:amazon_products]).to have_key(isbn)
    end

    it 'takes the title from the text of the link, which the writer chose' do
      article = Article.new
      body = %(<p>Read <a href="https://www.amazon.com/dp/#{isbn}"><em>The Ruby</em> Way</a> twice.</p>)
      filter.filtertext(nil, article, body, {})
      expect(article.whiteboard[:amazon_products][isbn][:title]).to eq('The Ruby Way')
    end

    it 'has no title for a bare URL, or a link whose text is only the URL' do
      article = Article.new
      url = 'https://www.amazon.com/dp/0226500667'
      filter.filtertext(nil, article, %(See https://www.amazon.com/dp/#{isbn} and <a href="#{url}">#{url}</a>), {})
      expect(article.whiteboard[:amazon_products].transform_values { |v| v[:title] })
        .to eq(isbn => nil, '0226500667' => nil)
    end

    it 'flags an Audible edition from the URL slug' do
      article = Article.new
      filter.filtertext(nil, article, 'https://www.amazon.com/Some-Audible-Book/dp/B0FCSM5T7M', {})
      expect(article.whiteboard[:amazon_products]['B0FCSM5T7M'][:audible]).to be true
    end

    # The macro emits an ISBN-10 Amazon URL, which this same pass then scans. A
    # citation given as ISBN-13 must not come back as a second untitled entry.
    it 'does not double-count a macro citation via the URL it emits' do
      article = Article.new
      body = '<typo:amazon isbn="9780596516178" title="TRPL" />'
      filter.filtertext(nil, article, body, {})
      expect(article.whiteboard[:amazon_products].keys).to eq([isbn])
      expect(article.whiteboard[:amazon_products][isbn][:title]).to eq('TRPL')
    end
  end
end
