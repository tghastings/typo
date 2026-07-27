# frozen_string_literal: true

# Shows covers for books cited in the body of the page.
#
# The class name is load-bearing: `sidebars.type` stores 'AmazonSidebar' for
# existing installs, so renaming it would orphan those rows. Covers now come from
# Open Library rather than Amazon, and an Associates ID is optional.
class AmazonSidebar < Sidebar
  description 'Shows covers for books linked or cited in the body of the page'

  setting :title, 'Cited books'
  setting :maxlinks, 4
  setting :link_target, 'amazon',
          label: 'Link covers to',
          choices: [%w[Amazon amazon],
                    ['Open Library', 'openlibrary'],
                    ['Bookshop.org', 'bookshop'],
                    ['No link', 'none']]
  setting :associate_id, '',
          label: 'Amazon Associates ID (optional)'

  attr_accessor :products

  def parse_request(contents, _request_params)
    all_products = {}

    contents.to_a.each do |item|
      # Re-render the body so the text filter repopulates the whiteboard; the
      # cached copy may predate the article's current set of citations.
      if item.respond_to?(:whiteboard) && item.respond_to?(:html)
        item.whiteboard.delete(:amazon_products)
        item.html(:body)
      end

      all_products.merge!(item.whiteboard[:amazon_products]) if item.whiteboard[:amazon_products].is_a?(Hash)
    end

    self.products = all_products.first(maxlinks.to_i).to_h
  end

  def cover_urls_for(identifier)
    BookRef.cover_urls(identifier)
  end

  def link_url_for(identifier)
    BookRef.buy_url(identifier, target: link_target, associate_id: associate_id)
  end
end
