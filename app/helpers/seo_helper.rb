# frozen_string_literal: true

# Metadata for search engines and link previews: who writes the blog, and on
# a post, what the post is. Drawn from the author's profile (name, bio,
# website, GitHub, LinkedIn, Twitter in admin > profile) and the blog's settings, so it stays
# true when those change. Used by the Scribbish 2027 layout.
module SeoHelper
  # The person the blog is about: on a post, whoever wrote it; elsewhere the
  # first administrator.
  def seo_person(article = nil)
    article&.user ||
      User.joins(:profile).where(profiles: { label: 'admin' }).order(:id).first ||
      User.order(:id).first
  end

  def seo_person_name(user)
    [user.firstname, user.lastname].compact_blank.join(' ').presence || user.name.presence || this_blog.blog_name
  end

  def seo_twitter_handle(user)
    handle = user.twitter.to_s.strip.sub(%r{\Ahttps?://(www\.)?(twitter|x)\.com/}, '').delete_prefix('@')
    "@#{handle}" if handle.present?
  end

  # The author's GitHub and LinkedIn, as [label, url] pairs, for the ones
  # filled in. "github.com/you" is accepted as well as a full URL.
  def seo_profiles(user)
    { 'GitHub' => user.github, 'LinkedIn' => user.linkedin }.filter_map do |label, value|
      value = value.to_s.strip
      next if value.blank?

      [label, value.match?(%r{\Ahttps?://}i) ? value : "https://#{value}"]
    end
  end

  # Description for the page: the page's own, a post's opening, or the blog's.
  def seo_description(article = nil)
    return @description if @description.present?

    if article
      text = strip_tags(article.html(:body)).squish
      return truncate(text, length: 200, separator: ' ') if text.present?
    end
    this_blog.meta_description.presence
  end

  def seo_json_ld(article = nil)
    user = seo_person(article)
    me = "#{this_blog.base_url}/#me"
    handle = seo_twitter_handle(user)
    person = {
      '@type' => 'Person', '@id' => me, 'name' => seo_person_name(user), 'url' => this_blog.base_url,
      'description' => user.description.presence,
      'sameAs' => [user.url.presence, *seo_profiles(user).map(&:last),
                   handle && "https://x.com/#{handle.delete_prefix('@')}"].compact.presence
    }.compact
    site = { '@type' => 'WebSite', 'name' => this_blog.blog_name, 'url' => this_blog.base_url, 'author' => { '@id' => me } }
    graph = [person, site]
    if article&.published_at
      graph << {
        '@type' => 'BlogPosting', 'headline' => article.title, 'url' => article.permalink_url,
        'datePublished' => article.published_at.iso8601, 'dateModified' => article.updated_at&.iso8601,
        'description' => seo_description(article), 'keywords' => article.tags.map(&:display_name).sort.presence,
        'author' => { '@id' => me }, 'isPartOf' => { '@type' => 'WebSite', 'url' => this_blog.base_url }
      }.compact
    end
    # json_escape keeps a title such as "</script>" from ending the tag early
    tag.script(json_escape({ '@context' => 'https://schema.org', '@graph' => graph }.to_json).html_safe,
               type: 'application/ld+json')
  end
end
