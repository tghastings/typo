class Typo
  class Textfilter
    class Amazon < TextFilterPlugin::MacroPost
      plugin_display_name "Amazon"
      plugin_description "Extract Amazon product ASINs for the Amazon sidebar"

      # Match Amazon product URLs and extract ASIN and optional title from URL slug
      # Handles URLs like:
      #   https://www.amazon.com/dp/B0FCSM5T7M
      #   https://www.amazon.com/Product-Name/dp/B0FCSM5T7M/ref=...
      #   https://www.amazon.com/gp/product/B0FCSM5T7M
      AMAZON_URL_REGEX = %r{
        https?://(?:www\.)?amazon\.com/
        (?:([^/]+)/)?         # Optional product title slug (captured)
        (?:[^/]+/)*?          # Other optional path segments
        (?:
          dp/|
          gp/product/|
          exec/obidos/ASIN/|
          o/ASIN/|
          gp/aw/d/
        )
        ([A-Z0-9]{10})        # ASIN (10 alphanumeric chars)
      }xi

      def self.help_text
        %{
Cite a book by ISBN. No Amazon Associates account is needed — covers come from
Open Library, and links are emitted untagged unless you configure an Associates
ID on the Cited Books sidebar.

    <typo:amazon isbn="0596516177" title="The Ruby Programming Language">Check out this book!</typo:amazon>

Either ISBN-10 or ISBN-13 works, with or without hyphens:

    <typo:amazon isbn="978-0-596-51617-8" title="The Ruby Programming Language" />

`asin` is accepted as a synonym for `isbn`, so existing posts keep working. For
most books the two are the same string.

Amazon URLs in your content are still detected automatically:

    Check out this book: https://www.amazon.com/dp/0596516177

Kindle and Audible editions (identifiers starting with "B0") are not books in
Open Library, so they link correctly but show a placeholder instead of a cover.
}
      end

      # Override filtertext to also scan for Amazon URLs (not just <typo:amazon> tags)
      def self.filtertext(blog, content, text, params)
        # First, run the standard macro processing for <typo:amazon> tags
        text = super(blog, content, text, params)

        # Then scan for Amazon URLs and extract ASINs
        if content
          titles = link_titles(text)
          text.scan(AMAZON_URL_REGEX).each do |match|
            title_slug, raw_asin = match
            next unless raw_asin

            # Canonicalize so a URL emitted by our own macro above does not
            # register as a second, untitled citation of the same book.
            asin = BookRef.canonical(raw_asin)

            content.whiteboard[:amazon_products] ||= {}
            unless content.whiteboard[:amazon_products][asin]
              # Detect Audible products from URL
              is_audible = title_slug&.match?(/\bAudible\b/i)

              # Not the URL slug, which is unreliable; the text of the link,
              # which the writer chose, or <typo:amazon title="..."> for a bare URL
              content.whiteboard[:amazon_products][asin] = { title: titles[asin], audible: is_audible }
            end
          end
        end

        text
      end

      # { asin => text } for each link to an Amazon product. This runs after
      # Markdown, so [The Title](https://www.amazon.com/dp/...) is an <a> by now.
      # A link whose text is just its URL gives no title.
      def self.link_titles(html)
        html.scan(%r{<a\s[^>]*href=["']([^"']+)["'][^>]*>(.*?)</a>}mi).each_with_object({}) do |(href, inner), titles|
          match = href.match(AMAZON_URL_REGEX)
          next unless match && match[2]

          label = inner.gsub(/<[^>]+>/, '').squish
          next if label.empty? || label.match?(%r{\Ahttps?://}i)

          titles[BookRef.canonical(match[2])] ||= CGI.unescapeHTML(label)
        end
      end

      def self.macrofilter(_blog, content, attrib, _params, text = '')
        identifier = BookRef.canonical(attrib['isbn'] || attrib['asin'])
        return text if identifier.empty?

        title = attrib['title']

        if content
          content.whiteboard[:amazon_products] ||= {}
          content.whiteboard[:amazon_products][identifier] = { title: title }
        end

        url = BookRef.buy_url(identifier, target: link_target, associate_id: associate_id)
        display = text.presence || title.presence || identifier

        return display unless url

        %(<a href="#{url}" class="amazon-product" rel="nofollow">#{display}</a>)
      end

      # Link settings live on the sidebar so the macro and the sidebar agree on
      # where a citation points. Both are optional: with no sidebar configured,
      # links go to Amazon untagged.
      def self.sidebar_config
        Sidebar.where(type: 'AmazonSidebar').first&.config || {}
      rescue StandardError
        {}
      end

      def self.link_target
        sidebar_config['link_target'].presence || 'amazon'
      end

      def self.associate_id
        sidebar_config['associate_id']
      end
    end
  end
end
