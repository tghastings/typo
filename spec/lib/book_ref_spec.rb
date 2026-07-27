# frozen_string_literal: true

require 'spec_helper'

describe BookRef do
  # The Ruby Programming Language — ISBN-10 and ISBN-13 for the same book.
  let(:isbn10) { '0596516177' }
  let(:isbn13) { '9780596516178' }

  describe '.normalize' do
    it 'strips hyphens and spaces' do
      expect(described_class.normalize('978-0-596-51617-8')).to eq(isbn13)
      expect(described_class.normalize(' 0 596 51617 7 ')).to eq(isbn10)
    end

    it 'upcases so the ISBN-10 X check digit is recognised' do
      expect(described_class.normalize('080442957x')).to eq('080442957X')
    end

    it 'returns an empty string for nil' do
      expect(described_class.normalize(nil)).to eq('')
    end
  end

  describe '.isbn?' do
    it 'accepts a valid ISBN-10' do
      expect(described_class.isbn?(isbn10)).to be true
    end

    it 'accepts a valid ISBN-10 with an X check digit' do
      expect(described_class.isbn?('080442957X')).to be true
    end

    it 'accepts a valid ISBN-13' do
      expect(described_class.isbn?(isbn13)).to be true
    end

    it 'accepts a hyphenated ISBN' do
      expect(described_class.isbn?('978-0-596-51617-8')).to be true
    end

    it 'rejects a Kindle/Audible ASIN' do
      expect(described_class.isbn?('B0FCSM5T7M')).to be false
    end

    it 'rejects a 10-digit string with a bad check digit' do
      expect(described_class.isbn?('0596516170')).to be false
    end

    it 'rejects a 13-digit string with a bad check digit' do
      expect(described_class.isbn?('9780596516179')).to be false
    end

    it 'rejects blank input' do
      expect(described_class.isbn?('')).to be false
      expect(described_class.isbn?(nil)).to be false
    end
  end

  describe '.to_isbn10' do
    it 'returns an ISBN-10 unchanged' do
      expect(described_class.to_isbn10(isbn10)).to eq(isbn10)
    end

    it 'converts a 978-prefixed ISBN-13' do
      expect(described_class.to_isbn10(isbn13)).to eq(isbn10)
    end

    it 'returns nil for a 979-prefixed ISBN-13, which has no ISBN-10 form' do
      expect(described_class.to_isbn10('9791234567896')).to be_nil
    end

    it 'returns nil for a non-ISBN' do
      expect(described_class.to_isbn10('B0FCSM5T7M')).to be_nil
    end
  end

  describe '.cover_url' do
    it 'builds an Open Library URL from an ISBN' do
      expect(described_class.cover_url(isbn10))
        .to eq("https://covers.openlibrary.org/b/isbn/#{isbn10}-M.jpg?default=false")
    end

    it 'sets default=false so a miss 404s instead of returning a blank image' do
      expect(described_class.cover_url(isbn10)).to include('default=false')
    end

    it 'honours the requested size' do
      expect(described_class.cover_url(isbn10, :large)).to include("#{isbn10}-L.jpg")
      expect(described_class.cover_url(isbn10, :small)).to include("#{isbn10}-S.jpg")
    end

    it 'falls back to medium for an unknown size' do
      expect(described_class.cover_url(isbn10, :enormous)).to include("#{isbn10}-M.jpg")
    end

    it 'normalises a hyphenated ISBN into the URL' do
      expect(described_class.cover_url('978-0-596-51617-8')).to include("#{isbn13}-M.jpg")
    end

    it 'returns nil for a non-ISBN ASIN, so the caller can show a placeholder' do
      expect(described_class.cover_url('B0FCSM5T7M')).to be_nil
    end

    it 'requires no API key or account' do
      expect(described_class.cover_url(isbn10)).not_to match(/key|token|tag=/i)
    end
  end

  # Open Library's cover collection is incomplete — it can know a book (title,
  # author, OLID) and still have no image for it. Smaller publishers are hit
  # hardest. When that happens the Amazon image endpoint usually still has one,
  # so a cover source has to be a chain, not a single choice.
  describe '.cover_urls' do
    it 'tries Open Library first' do
      expect(described_class.cover_urls(isbn10).first).to include('covers.openlibrary.org')
    end

    it 'falls back to the Amazon image when Open Library has no cover' do
      expect(described_class.cover_urls(isbn10).last).to include('images-na.ssl-images-amazon.com')
    end

    it 'offers both sources for an ISBN' do
      expect(described_class.cover_urls(isbn10).size).to eq(2)
    end

    it 'keys the Amazon fallback by ISBN-10 even when given an ISBN-13' do
      expect(described_class.cover_urls(isbn13).last).to include("/P/#{isbn10}.")
    end

    it 'offers only the Amazon source for a non-ISBN ASIN' do
      urls = described_class.cover_urls('B0FCSM5T7M')
      expect(urls.size).to eq(1)
      expect(urls.first).to include('images-na.ssl-images-amazon.com')
    end

    it 'returns nothing for blank input' do
      expect(described_class.cover_urls('')).to be_empty
      expect(described_class.cover_urls(nil)).to be_empty
    end
  end

  describe '.buy_url' do
    it 'emits an untagged Amazon link when no associate id is set' do
      expect(described_class.buy_url(isbn10))
        .to eq("https://www.amazon.com/dp/#{isbn10}")
    end

    it 'treats a blank associate id as absent' do
      expect(described_class.buy_url(isbn10, associate_id: '   ')).not_to include('tag=')
    end

    it 'appends the tag when an associate id is set' do
      expect(described_class.buy_url(isbn10, associate_id: 'mytag-20'))
        .to eq("https://www.amazon.com/dp/#{isbn10}?tag=mytag-20")
    end

    it 'converts ISBN-13 to ISBN-10 because Amazon addresses books by ASIN' do
      expect(described_class.buy_url(isbn13)).to eq("https://www.amazon.com/dp/#{isbn10}")
    end

    it 'falls back to Amazon search for a 979 ISBN-13 with no ASIN form' do
      url = described_class.buy_url('9791234567896')
      expect(url).to eq('https://www.amazon.com/s?k=9791234567896')
    end

    it 'uses & when appending a tag to a search URL that already has a query' do
      url = described_class.buy_url('9791234567896', associate_id: 'mytag-20')
      expect(url).to eq('https://www.amazon.com/s?k=9791234567896&tag=mytag-20')
    end

    it 'links to Open Library when asked' do
      expect(described_class.buy_url(isbn10, target: 'openlibrary'))
        .to eq("https://openlibrary.org/isbn/#{isbn10}")
    end

    it 'links to Bookshop.org when asked' do
      expect(described_class.buy_url(isbn10, target: 'bookshop'))
        .to eq("https://bookshop.org/book/#{isbn10}")
    end

    it 'returns nil when the target is none' do
      expect(described_class.buy_url(isbn10, target: 'none')).to be_nil
    end

    it 'returns nil for a non-ISBN on a target that only understands ISBNs' do
      expect(described_class.buy_url('B0FCSM5T7M', target: 'openlibrary')).to be_nil
      expect(described_class.buy_url('B0FCSM5T7M', target: 'bookshop')).to be_nil
    end

    it 'still links a Kindle/Audible ASIN to Amazon' do
      expect(described_class.buy_url('B0FCSM5T7M'))
        .to eq('https://www.amazon.com/dp/B0FCSM5T7M')
    end

    it 'returns nil for blank input' do
      expect(described_class.buy_url('')).to be_nil
      expect(described_class.buy_url(nil)).to be_nil
    end
  end
end
