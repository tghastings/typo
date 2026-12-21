# frozen_string_literal: true

require 'spec_helper'

# No other spec renders a theme, so these cover what the Scribbish 2027 layout
# and views promise. CSS appearance is checked by eye, not here.
RSpec.describe 'Scribbish 2027 theme', type: :request do
  let!(:blog) { create(:blog, theme: 'scribbish_2027') }
  let!(:article) do
    create(:article, title: 'Ruby 4.0', permalink: 'ruby-4-0', published: true, allow_comments: true,
                     published_at: Time.zone.local(2026, 12, 14),
                     body: "<pre><code class=\"language-ruby\"># a comment\nputs 'hi'</code></pre>")
  end

  def page
    Nokogiri::HTML(response.body)
  end

  describe 'reading an article' do
    before { get '/2026/12/14/ruby-4-0' }

    it 'renders with the theme layout' do
      expect(response).to have_http_status(:ok)
      expect(page.at_css("#content #article-#{article.id}")).to be_present
      expect(page.at_css('#footer').text).to include('scribbish 2027')
    end

    it 'loads the theme stylesheet and the sidebar widget styles' do
      hrefs = page.css('link[rel=stylesheet]').map { |l| l['href'] }
      expect(hrefs).to include(a_string_starting_with('/stylesheets/theme/application.css'),
                               '/stylesheets/flickr_sidebar.css', '/stylesheets/amazon_sidebar.css')
    end

    it 'loads the 2026 syntax highlighting setup and the notebook line snapping' do
      scripts = page.css('script[src]').map { |s| s['src'] }
      expect(scripts).to include(a_string_including('prismjs'), '/javascripts/prism-setup.js',
                                 '/javascripts/theme/notebook.js')
    end

    it 'shows the comment form toggle with a real » rather than an escaped entity' do
      expect(response.body).to include('leave url/email »')
      expect(response.body).not_to include('&amp;#187;')
    end
  end

  describe 'metadata about the author, for search engines and link previews' do
    let(:author) { article.user }

    def json_ld
      JSON.parse(page.at_css('script[type="application/ld+json"]').text)['@graph']
    end

    def meta(key)
      page.at_css("meta[property='#{key}'], meta[name='#{key}']")&.[]('content')
    end

    before do
      author.update!(firstname: 'Tom', lastname: 'Hastings', url: 'https://example.com',
                     twitter: '@example', description: 'Teaches software engineering.',
                     github: 'github.com/example', linkedin: 'https://www.linkedin.com/in/example')
      article.tags << Tag.get('ruby')
      blog.update!(meta_description: 'Notes on Rails and teaching')
    end

    context 'on a post' do
      before { get '/2026/12/14/ruby-4-0' }

      it 'names the author and links the profiles that are theirs' do
        person = json_ld.find { |n| n['@type'] == 'Person' }
        expect(person).to include('name' => 'Tom Hastings', 'url' => blog.base_url,
                                  'description' => 'Teaches software engineering.',
                                  'sameAs' => ['https://example.com', 'https://github.com/example',
                                               'https://www.linkedin.com/in/example', 'https://x.com/example'])
        expect(meta('author')).to eq('Tom Hastings')
      end

      it 'puts GitHub and LinkedIn icons in the header, linked as the author\'s own profiles' do
        links = page.css('#header .elsewhere a')
        expect(links.to_h { |a| [a['aria-label'], a['href']] })
          .to eq('GitHub' => 'https://github.com/example', 'LinkedIn' => 'https://www.linkedin.com/in/example')
        expect(links.map { |a| a['rel'] }.uniq).to eq(['me'])
        expect(links.map { |a| a.css('svg').size }).to eq([1, 1])
      end

      it 'describes the post as a blog post written by that person' do
        post = json_ld.find { |n| n['@type'] == 'BlogPosting' }
        expect(post).to include('headline' => 'Ruby 4.0', 'url' => article.permalink_url,
                                'keywords' => ['ruby'], 'author' => { '@id' => "#{blog.base_url}/#me" })
        expect(post['datePublished']).to start_with('2026-12-14')
      end

      it 'gives link previews the post title, type, address and dates' do
        expect(meta('og:type')).to eq('article')
        expect(meta('og:title')).to eq('Ruby 4.0')
        expect(meta('og:url')).to eq(article.permalink_url)
        expect(meta('og:site_name')).to eq(blog.blog_name)
        expect(meta('article:published_time')).to start_with('2026-12-14')
        expect(meta('article:tag')).to eq('ruby')
        expect(meta('twitter:card')).to eq('summary')
        expect(meta('twitter:creator')).to eq('@example')
      end
    end

    context 'on the home page' do
      before { get '/' }

      it 'describes the site as the author\'s own, described as in the SEO settings' do
        site = json_ld.find { |n| n['@type'] == 'WebSite' }
        expect(site).to include('name' => blog.blog_name, 'url' => blog.base_url,
                                'author' => { '@id' => "#{blog.base_url}/#me" })
        expect(meta('og:type')).to eq('website')
        expect(meta('og:description')).to eq(page.at_css('meta[name=description]')['content']).and be_present
        expect(json_ld.map { |n| n['@type'] }).not_to include('BlogPosting')
      end
    end

    it 'leaves out profile details that are not filled in' do
      author.update!(firstname: '', lastname: '', url: '', twitter: '', description: '', github: '', linkedin: '')
      get '/2026/12/14/ruby-4-0'
      person = json_ld.find { |n| n['@type'] == 'Person' }
      expect(person['name']).to eq(author.name)
      expect(person.keys).not_to include('sameAs', 'description')
      expect(meta('twitter:creator')).to be_nil
      expect(page.at_css('#header .elsewhere')).to be_nil
    end

    it 'cannot be broken out of by a post title' do
      article.update!(title: 'Escaping </script><script>alert(1)</script>')
      get '/2026/12/14/ruby-4-0'
      expect(page.css('script').map(&:text).join).not_to include('alert(1)</script>')
      expect(json_ld.find { |n| n['@type'] == 'BlogPosting' }['headline']).to eq('Escaping </script><script>alert(1)</script>')
    end
  end

  describe 'the scrapbook of photos in the header' do
    def add_flickr(position: 0)
      FlickrSidebar.new(active_position: position, blog_id: blog.id).tap do |sidebar|
        sidebar.show_example_content = true
        sidebar.photo_count = '12'
        sidebar.save!
      end
    end

    it 'shows a few of the latest photos as snapshots that open full size' do
      add_flickr
      get '/2026/12/14/ruby-4-0'
      snaps = page.css('#header .scrapbook .snap')
      photos = FlickrSidebar::EXAMPLE_PHOTOS.first(5)
      expect(snaps.size).to eq(5)
      expect(snaps.map { |a| a['data-full-src'] }).to eq(photos.map(&:url_m))
      expect(snaps.map { |a| a.at_css('img')['alt'] }).to eq(photos.map(&:title))
      expect(page.at_css('dialog#scrapbook-viewer img')).to be_present
    end

    it 'takes the photos out of the sidebar, so they are not shown twice' do
      add_flickr
      ArchivesSidebar.create!(active_position: 1, blog_id: blog.id, config: ArchivesSidebar.new.config)
      get '/2026/12/14/ruby-4-0'
      expect(page.css('#sidebar .flickr-sidebar')).to be_empty
      expect(page.css('#sidebar > .sticky-note.archives-sidebar')).not_to be_empty
    end

    it 'is not there when no photos are set up' do
      get '/2026/12/14/ruby-4-0'
      expect(page.at_css('#header .scrapbook')).to be_nil
    end

    it 'loads the script that opens a photo' do
      add_flickr
      get '/2026/12/14/ruby-4-0'
      expect(page.css('script[src]').map { |s| s['src'] }).to include('/javascripts/theme/scrapbook.js')
    end
  end

  describe 'the pages, as sticky page flags under the name' do
    before do
      PageSidebar.create!(active_position: 0, blog_id: blog.id, config: PageSidebar.new.config)
      ArchivesSidebar.create!(active_position: 1, blog_id: blog.id, config: ArchivesSidebar.new.config)
    end

    it 'flags every published page, in title order, and leaves them out of the sidebar' do
      create(:page, name: 'teaching', title: 'Teaching')
      create(:page, name: 'about', title: 'About')
      create(:page, name: 'draft', title: 'Draft', published: false, state: 'draft')
      get '/2026/12/14/ruby-4-0'
      flags = page.css('#header nav.page-flags a')
      expect(flags.map { |a| a.text.strip }).to eq(%w[About Teaching])
      expect(flags.map { |a| URI(a['href']).path }).to eq(['/pages/about', '/pages/teaching'])
      expect(page.css('#sidebar .page-sidebar')).to be_empty
      expect(page.css('#sidebar > .sticky-note.archives-sidebar')).not_to be_empty
    end

    it 'draws an outdoors doodle on each flag: tent, mountains, fish, horseshoe, campfire, then round again' do
      %w[A B C D E F].each { |t| create(:page, name: t.downcase, title: t) }
      get '/2026/12/14/ruby-4-0'
      doodles = page.css('#header nav.page-flags a').map { |a| a.at_css('svg.doodle[aria-hidden="true"]')&.[]('data-doodle') }
      expect(doodles).to eq(%w[tent mountains fish horseshoe campfire tent])
    end

    it 'marks the flag of the page being read' do
      create(:page, name: 'about', title: 'About')
      create(:page, name: 'teaching', title: 'Teaching')
      get '/pages/teaching'
      current = page.css('#header nav.page-flags a[aria-current="page"]')
      expect(current.map { |a| a.text.strip }).to eq(['Teaching'])
    end

    it 'shows no flags when there are no pages' do
      get '/2026/12/14/ruby-4-0'
      expect(page.at_css('#header nav.page-flags')).to be_nil
    end
  end

  describe 'the site header' do
    it 'shows the blog name but not the subtitle, even when one is set' do
      blog.update!(blog_subtitle: 'Per Scientiam Aedificamus')
      get '/2026/12/14/ruby-4-0'
      expect(page.at_css('#header h1').text.strip).to eq(blog.blog_name)
      expect(page.at_css('#header').text).not_to include('Per Scientiam Aedificamus')
    end
  end

  describe 'the post header' do
    it 'has no "Posted by" byline' do
      get '/2026/12/14/ruby-4-0'
      expect(page.at_css("#article-#{article.id} .title")).to be_present
      expect(response.body).not_to include('Posted by')
    end
  end

  describe 'paging through posts' do
    before do
      blog.update!(limit_article_display: 1)
      create(:article, title: 'Older', published: true, published_at: Time.zone.local(2026, 12, 1))
      get '/'
    end

    it 'puts the pager under the paper, not on it' do
      expect(page.at_css('#page > #pager .pagination')).to be_present
      expect(page.at_css('#content .pagination')).to be_nil
    end

    it 'shows no pager on a single post' do
      get '/2026/12/14/ruby-4-0'
      expect(page.at_css('#pager')).to be_nil
    end
  end

  describe 'the margin note beside each post' do
    def note
      page.at_css("#article-#{article.id} .margin-note")
    end

    it 'shows the date with the day on its own, ready to be circled' do
      get '/2026/12/14/ruby-4-0'
      expect(note.at_css('abbr.published')['title']).to eq(article.published_at.xmlschema)
      expect(note.css('.month, .day, .year').map(&:text)).to eq(%w[Dec 14 2026])
    end

    it 'lists the tags in the margin, sorted, instead of in the footer' do
      article.keywords = 'teaching, ruby'
      article.save!
      get '/2026/12/14/ruby-4-0'
      expect(note.css('.margin-tags a[rel=tag]').map(&:text)).to eq(%w[ruby teaching])
      expect(page.at_css('ul.meta li.tags')).to be_nil
    end

    it 'leaves the tag list out for a post with no tags' do
      get '/2026/12/14/ruby-4-0'
      expect(note.at_css('.margin-tags')).to be_nil
    end
  end

  describe 'the sidebar' do
    before do
      [TagSidebar, ArchivesSidebar].each_with_index do |klass, i|
        klass.create!(active_position: i, blog_id: blog.id, config: klass.new.config)
      end
    end

    def notes
      page.css('#sidebar > .sticky-note')
    end

    it 'puts each sidebar section on its own sticky note, in order' do
      article.tags << Tag.get('ruby')
      get '/2026/12/14/ruby-4-0'
      expect(notes.map { |n| n['class'] }).to eq(['sticky-note tag-sidebar', 'sticky-note archives-sidebar'])
      expect(notes.map { |n| n.css('h3').size }).to eq([1, 1])
    end

    it 'leaves out a note for a section with nothing to show' do
      get '/2026/12/14/ruby-4-0'
      expect(notes.map { |n| n['class'] }).to eq(['sticky-note archives-sidebar'])
    end
  end

  describe 'the desk games' do
    before do
      ArchivesSidebar.create!(active_position: 0, blog_id: blog.id, config: ArchivesSidebar.new.config)
      get '/2026/12/14/ruby-4-0'
    end

    it 'loads the coffee and paper airplane scripts' do
      scripts = page.css('script[src]').map { |s| s['src'] }
      expect(scripts).to include('/javascripts/theme/coffee.js', '/javascripts/theme/airplanes.js',
                                 '/javascripts/theme/paper-toss.js', '/javascripts/theme/cited-books.js')
    end

    it 'puts the mug below the sticky notes, as a control people can reach' do
      mug = page.at_css('#sidebar > #coffee-spot #desk-mug')
      expect(mug['role']).to eq('button')
      expect(mug['tabindex']).to eq('0')
      expect(mug['aria-label']).to start_with('Coffee tumbler. Drag it')
      expect(mug.at_css('.mug-coffee')['clip-path']).to eq('url(#mug-level)')
    end

    it 'lets the post be grabbed by its margin to tear the page out, without a button' do
      post = page.at_css('#content > .atomentry')
      expect(post.at_css('> span.tear-grip')['aria-hidden']).to eq('true')
      expect(post.css('button')).to be_empty
    end

    it 'gives every sticky note the small drag hint' do
      notes = page.css('#sidebar > .sticky-note')
      expect(notes).not_to be_empty
      expect(notes.map { |n| n.css('.fly-hint').size }.uniq).to eq([1])
    end
  end

  # Findings from the W3C Nu HTML Checker, held fixed here
  describe 'valid HTML' do
    it 'gives the search note a working search box that its label points at' do
      SearchSidebar.create!(active_position: 0, blog_id: blog.id, config: SearchSidebar.new.config)
      get '/2026/12/14/ruby-4-0'
      form = page.at_css('#sidebar .search-sidebar form#sform')
      expect(form['method']).to eq('get')
      expect(form.at_css('input#q[type="search"][name="q"][placeholder]')).to be_present
      expect(form.at_css('button[type="submit"]')['aria-label']).to eq('Search')
      expect(page.at_css('#sidebar .search-sidebar label')['for']).to eq('q')
    end

    it 'heads the comments with a real heading the #comments links land on, not an obsolete named anchor' do
      create(:comment, article: article, body: 'Nice')
      get '/2026/12/14/ruby-4-0'
      expect(page.at_css('#content h3#comments')).to be_present
      expect(page.css('a[name]')).to be_empty
    end

    it 'keeps the comment form from restoring a stale token, in a way that is valid' do
      get '/2026/12/14/ruby-4-0'
      form = page.at_css('form#commentform')
      expect(form['autocomplete']).to eq('off')
      expect(form.at_css('input[type="hidden"][name="authenticity_token"]')['value']).to be_present
      expect(form.css('input[type="hidden"][autocomplete]')).to be_empty
    end

    it 'gives the archives a heading above the months, so no level is skipped' do
      get '/archives'
      first = page.css('#content h2, #content h3').first
      expect([first&.name, first&.text&.strip]).to eq(%w[h2 Archives])
    end
  end

  describe 'search results' do
    before do
      create(:article, title: 'Camping with Ruby', published: true, published_at: Time.zone.local(2026, 12, 10),
                       body: "Packed the tent for the mountains. <pre><code># Output\nputs 'campfire'</code></pre> " \
                             "#{'Then the trout were biting all along the river bank. ' * 8}")
      get '/search?q=Camping'
    end

    it 'says what was searched for, above the results' do
      expect(page.at_css('#content h2')&.text).to eq('Search results for “Camping”')
      expect(page.at_css('#content h3 a')&.text).to eq('Camping with Ruby')
    end

    it 'prints the search term as text, never as markup' do
      create(:article, title: '<b>x</b>', published: true, body: 'x')
      get '/search', params: { q: '<b>x</b>' }
      expect(response.body).to include('Search results for “&lt;b&gt;x&lt;/b&gt;”')
      expect(page.at_css('#content h2 b')).to be_nil
    end

    it 'leaves code samples out of the excerpt and ends it on a whole word' do
      excerpt = page.at_css('#content .search-result p').text
      expect(excerpt).to start_with('Packed the tent for the mountains. Then the trout')
      expect(excerpt).not_to include('# Output', 'puts')
      expect(excerpt).to end_with('…')
      expect(excerpt.delete_suffix('…').split.last).to be_in(%w[Then the trout were biting all along river bank.])
    end
  end

  describe 'a comment from someone who left a website' do
    before do
      create(:comment, article: article, author: 'Linus', url: 'https://example.com', body: 'Nice')
      get '/2026/12/14/ruby-4-0'
    end

    it 'links their name instead of printing the link as text' do
      link = page.at_css('#commentList cite a')
      expect(link&.text).to eq('Linus')
      expect(link['href']).to eq('https://example.com')
      expect(link['rel']).to eq('nofollow')
      expect(response.body).not_to include('&lt;a href=')
    end
  end

  describe 'serving its own files' do
    %w[application.css layout.css header.css content.css code.css notebook.css sticky-notes.css
       coffee.css paper-toss.css scrapbook.css page-flags.css cited-books.css].each do |file|
      it "serves stylesheets/#{file}" do
        get "/stylesheets/theme/#{file}"
        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq('text/css')
      end
    end

    it 'serves javascript/notebook.js' do
      get '/javascripts/theme/notebook.js'
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('ResizeObserver')
    end

    %w[coffee.js airplanes.js paper-toss.js scrapbook.js cited-books.js].each do |file|
      it "serves javascript/#{file}" do
        get "/javascripts/theme/#{file}"
        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq('text/javascript')
      end
    end

    it 'answers 404 for a stylesheet it does not have' do
      get '/stylesheets/theme/missing.css'
      expect(response).to have_http_status(:not_found)
    end
  end
end
