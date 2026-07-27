# frozen_string_literal: true

# Resolves book cover images and purchase links from an ISBN or Amazon ASIN,
# without an Amazon Associates account or any API key.
#
# Covers come from Open Library, which serves them by ISBN over a plain URL —
# no key, no account, no server-side request from us. The browser fetches the
# image directly, so nothing here blocks a page render.
#
# ISBN-10 and Amazon's ASIN are the same string for most books, which is why a
# 10-character ASIN scraped out of an Amazon URL usually resolves a cover. ASINs
# that are not ISBNs (Kindle and Audible editions, which start with "B0") have no
# Open Library cover; `cover_url` returns nil for those and callers fall back to
# a placeholder.
module BookRef
  COVER_SIZES = { small: 'S', medium: 'M', large: 'L' }.freeze
  DEFAULT_COVER_SIZE = 'M'

  LINK_TARGETS = %w[amazon openlibrary bookshop none].freeze

  module_function

  # ISBNs are written with hyphens and spaces in about as many styles as there
  # are publishers. Strip them; upcase for the ISBN-10 'X' check digit.
  def normalize(identifier)
    identifier.to_s.strip.gsub(/[\s-]/, '').upcase
  end

  def isbn?(identifier)
    id = normalize(identifier)
    isbn10?(id) || isbn13?(id)
  end

  # One book, one key. A citation can arrive as an ISBN-13 from the macro and
  # again as an ISBN-10 from the Amazon URL the macro itself emits, so callers
  # that key a collection by identifier must canonicalize first or the same book
  # lands in it twice — once titled, once not.
  def canonical(identifier)
    to_isbn10(identifier) || normalize(identifier)
  end

  def isbn10?(identifier)
    id = normalize(identifier)
    return false unless id.match?(/\A\d{9}[\dX]\z/)

    sum = id.chars.each_with_index.sum do |char, index|
      (char == 'X' ? 10 : char.to_i) * (10 - index)
    end
    (sum % 11).zero?
  end

  def isbn13?(identifier)
    id = normalize(identifier)
    return false unless id.match?(/\A\d{13}\z/)

    sum = id.chars.each_with_index.sum do |char, index|
      char.to_i * (index.even? ? 1 : 3)
    end
    (sum % 10).zero?
  end

  # Amazon addresses books by ISBN-10, so a 978-prefixed ISBN-13 has to be
  # converted before it can be used in a /dp/ URL. 979-prefixed ISBN-13s have no
  # ISBN-10 equivalent and return nil.
  def to_isbn10(identifier)
    id = normalize(identifier)
    return id if isbn10?(id)
    return nil unless isbn13?(id) && id.start_with?('978')

    core = id[3, 9]
    sum = core.chars.each_with_index.sum { |char, index| char.to_i * (10 - index) }
    check = (11 - (sum % 11)) % 11
    "#{core}#{check == 10 ? 'X' : check}"
  end

  # A cover URL for the browser to fetch, or nil when we have no ISBN to ask about.
  #
  # `default=false` matters: without it Open Library answers a miss with a blank
  # placeholder image, which looks like a successful load and never triggers the
  # <img onerror> fallback. With it, a miss is a 404 and the fallback fires.
  def cover_url(identifier, size = :medium)
    id = normalize(identifier)
    return nil unless isbn?(id)

    suffix = COVER_SIZES.fetch(size.to_s.to_sym, DEFAULT_COVER_SIZE)
    "https://covers.openlibrary.org/b/isbn/#{id}-#{suffix}.jpg?default=false"
  end

  # Amazon's static image endpoint, keyed by ISBN-10. Used as a fallback because
  # Open Library's cover collection is incomplete: it will happily return full
  # metadata for a book it has no image for, and smaller publishers are missing
  # far more often than the big technical houses.
  #
  # Note this is an undocumented endpoint and hotlinking it outside the
  # Associates program is against Amazon's Conditions of Use. It is second in the
  # chain, not first, so it is only reached when Open Library has nothing.
  def amazon_cover_url(identifier)
    asin = canonical(identifier)
    return nil if asin.empty?

    "https://images-na.ssl-images-amazon.com/images/P/#{asin}.01._SCLZZZZZZZ_SX120_.jpg"
  end

  # Cover sources to try in order, best first. The browser walks this chain via
  # the <img> onerror handler; nothing here makes a server-side request.
  def cover_urls(identifier, size = :medium)
    [cover_url(identifier, size), amazon_cover_url(identifier)].compact.uniq
  end

  # Where the cover and title should link. Amazon links are emitted untagged
  # unless an Associates ID is configured, so the sidebar is useful without one.
  def buy_url(identifier, target: 'amazon', associate_id: nil)
    id = normalize(identifier)
    return nil if id.empty?

    case target.to_s
    when 'none'        then nil
    when 'openlibrary' then isbn?(id) ? "https://openlibrary.org/isbn/#{id}" : nil
    when 'bookshop'    then bookshop_url(id)
    else                    amazon_url(id, associate_id)
    end
  end

  def bookshop_url(identifier)
    id = normalize(identifier)
    isbn?(id) ? "https://bookshop.org/book/#{id}" : nil
  end

  def amazon_url(identifier, associate_id = nil)
    id = normalize(identifier)
    asin = to_isbn10(id) || id

    # A 979- ISBN-13 has no ASIN form, so fall back to a search rather than
    # emitting a /dp/ URL that will 404.
    url = if isbn13?(asin)
            "https://www.amazon.com/s?k=#{asin}"
          else
            "https://www.amazon.com/dp/#{asin}"
          end

    return url if associate_id.to_s.strip.empty?

    "#{url}#{url.include?('?') ? '&' : '?'}tag=#{associate_id.to_s.strip}"
  end
end
