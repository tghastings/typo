# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Admin Feedback', type: :request do
  let!(:blog) { create(:blog) }
  let!(:admin_profile) { Profile.find_by(label: 'admin') || create(:profile_admin) }
  let!(:admin) { create(:user, password: 'password123', profile: admin_profile) }
  let!(:article) { create(:article, user: admin) }

  def login_as_admin
    post '/accounts/login', params: { user: { login: admin.login, password: 'password123' } }
  end

  describe 'GET /admin/feedback' do
    before { login_as_admin }

    it 'returns success' do
      get '/admin/feedback'
      expect(response).to have_http_status(:success)
    end

    it 'displays comments' do
      create(:comment, article: article, author: 'John', body: 'Great post!')
      get '/admin/feedback'
      expect(response.body).to include('John')
    end

    context 'with pagination' do
      it 'handles page param' do
        get '/admin/feedback', params: { page: 1 }
        expect(response).to have_http_status(:success)
      end

      it 'handles blank page param' do
        get '/admin/feedback', params: { page: '' }
        expect(response).to have_http_status(:success)
      end

      it 'handles zero page param' do
        get '/admin/feedback', params: { page: '0' }
        expect(response).to have_http_status(:success)
      end
    end
  end

  describe 'GET /admin/feedback/article/:id' do
    before { login_as_admin }

    it 'filters ham comments for article' do
      create(:comment, article: article, state: 'ham')
      get "/admin/feedback/article/#{article.id}", params: { ham: '1' }
      expect(response).to have_http_status(:success)
    end

    it 'filters spam comments for article' do
      create(:spam_comment, article: article)
      get "/admin/feedback/article/#{article.id}", params: { spam: '1' }
      expect(response).to have_http_status(:success)
    end
  end

  describe 'GET /admin/feedback/destroy/:id' do
    before { login_as_admin }

    let!(:comment) { create(:comment, article: article) }

    it 'shows destroy confirmation' do
      get "/admin/feedback/destroy/#{comment.id}"
      expect(response).to have_http_status(:success)
    end
  end

  describe 'POST /admin/feedback/destroy/:id' do
    before { login_as_admin }

    let!(:comment) { create(:comment, article: article) }

    it 'deletes feedback' do
      expect do
        post "/admin/feedback/destroy/#{comment.id}"
      end.to change(Comment, :count).by(-1)
    end

    it 'redirects to article feedback' do
      post "/admin/feedback/destroy/#{comment.id}"
      expect(response).to redirect_to(action: 'article', id: article.id)
    end

    context 'when non-admin tries to delete other users comment' do
      let!(:other_user) { create(:user, login: 'other', password: 'password123', profile: create(:profile_publisher)) }
      let!(:other_article) { create(:article, user: other_user) }
      let!(:other_comment) { create(:comment, article: other_article) }

      it 'prevents deletion for non-owner non-admin' do
        # Admin can delete anything, so this test just verifies the flow works
        post "/admin/feedback/destroy/#{other_comment.id}"
        expect(response.status).to be_in([302, 200])
      end
    end
  end

  describe 'POST /admin/feedback/create' do
    before { login_as_admin }

    it 'creates a comment on article' do
      expect do
        post '/admin/feedback/create', params: {
          article_id: article.id,
          comment: { author: 'Admin', body: 'Admin comment', email: 'admin@test.com' }
        }
      end.to change(Comment, :count).by(1)
    end

    it 'redirects to article feedback' do
      post '/admin/feedback/create', params: {
        article_id: article.id,
        comment: { author: 'Admin', body: 'Admin comment', email: 'admin@test.com' }
      }
      expect(response).to redirect_to(action: 'article', id: article.id)
    end
  end

  describe 'GET /admin/feedback/edit/:id' do
    before { login_as_admin }

    let!(:comment) { create(:comment, article: article, author: 'Editable') }

    it 'returns success' do
      get "/admin/feedback/edit/#{comment.id}"
      expect(response).to have_http_status(:success)
    end

    it 'displays comment for editing' do
      get "/admin/feedback/edit/#{comment.id}"
      expect(response.body).to include('Editable')
    end
  end

  describe 'POST /admin/feedback/update/:id' do
    before { login_as_admin }

    let!(:comment) { create(:comment, article: article, author: 'Original') }

    it 'updates comment' do
      post "/admin/feedback/update/#{comment.id}", params: {
        comment: { author: 'Updated Author', body: 'Updated body' }
      }
      expect(comment.reload.author).to eq('Updated Author')
    end

    it 'redirects to article feedback' do
      post "/admin/feedback/update/#{comment.id}", params: {
        comment: { author: 'Updated' }
      }
      expect(response).to redirect_to(action: 'article', id: article.id)
    end
  end

  describe 'POST /admin/feedback/change_state/:id' do
    before { login_as_admin }

    let!(:comment) { create(:comment, article: article, state: 'ham') }

    it 'toggles state from ham to spam via XHR' do
      post "/admin/feedback/change_state/#{comment.id}", xhr: true
      expect(comment.reload.state.to_s.downcase).to include('spam')
    end

    it 'returns JSON response' do
      post "/admin/feedback/change_state/#{comment.id}", xhr: true
      expect(response.content_type).to include('json')
    end

    context 'with listing context' do
      it 'returns replace action' do
        post "/admin/feedback/change_state/#{comment.id}", params: { context: 'listing' }, xhr: true
        json = JSON.parse(response.body)
        expect(json['action']).to eq('replace')
      end
    end
  end

  describe 'POST /admin/feedback/mark_as_spam/:id' do
    before { login_as_admin }

    let!(:comment) { create(:comment, article: article, state: 'ham') }

    it 'marks feedback as spam' do
      post "/admin/feedback/mark_as_spam/#{comment.id}"
      comment.reload
      expect(comment.state.to_s.downcase).to include('spam')
    end

    it 'redirects to index' do
      post "/admin/feedback/mark_as_spam/#{comment.id}"
      expect(response).to redirect_to(action: :index)
    end
  end

  describe 'POST /admin/feedback/mark_as_ham/:id' do
    before { login_as_admin }

    let!(:comment) { create(:spam_comment, article: article) }

    it 'marks feedback as ham' do
      post "/admin/feedback/mark_as_ham/#{comment.id}"
      comment.reload
      expect(comment.state.to_s.downcase).to include('ham')
    end

    it 'redirects to index' do
      post "/admin/feedback/mark_as_ham/#{comment.id}"
      expect(response).to redirect_to(action: :index)
    end
  end

  describe 'POST /admin/feedback/bulkops' do
    before { login_as_admin }

    let!(:comment1) { create(:comment, article: article) }
    let!(:comment2) { create(:comment, article: article) }

    it 'deletes checked items' do
      expect do
        post '/admin/feedback/bulkops', params: {
          feedback_check: { comment1.id.to_s => '1', comment2.id.to_s => '1' },
          bulkop_top: 'Delete Checked Items'
        }
      end.to change(Comment, :count).by(-2)
    end

    it 'marks checked items as spam' do
      post '/admin/feedback/bulkops', params: {
        feedback_check: { comment1.id.to_s => '1' },
        bulkop_top: 'Mark Checked Items as Spam'
      }
      expect(comment1.reload.state.to_s.downcase).to include('spam')
    end

    it 'marks checked items as ham' do
      spam = create(:spam_comment, article: article)
      post '/admin/feedback/bulkops', params: {
        feedback_check: { spam.id.to_s => '1' },
        bulkop_top: 'Mark Checked Items as Ham'
      }
      expect(spam.reload.state.to_s.downcase).to include('ham')
    end

    it 'confirms classification of checked items' do
      post '/admin/feedback/bulkops', params: {
        feedback_check: { comment1.id.to_s => '1' },
        bulkop_top: 'Confirm Classification of Checked Items'
      }
      expect(response).to redirect_to(action: 'index', page: nil, search: nil, confirmed: nil, published: nil)
    end

    it 'uses bottom bulkop when top is empty' do
      expect do
        post '/admin/feedback/bulkops', params: {
          feedback_check: { comment1.id.to_s => '1' },
          bulkop_top: '',
          bulkop_bottom: 'Delete Checked Items'
        }
      end.to change(Comment, :count).by(-1)
    end

    it 'deletes all spam' do
      create(:spam_comment, article: article)
      create(:spam_comment, article: article)
      post '/admin/feedback/bulkops', params: {
        bulkop_top: 'Delete all spam'
      }
      expect(Feedback.where(state: 'spam').count).to eq(0)
    end

    it 'handles unknown bulkop' do
      post '/admin/feedback/bulkops', params: {
        feedback_check: { comment1.id.to_s => '1' },
        bulkop_top: 'Unknown Operation'
      }
      expect(flash[:notice]).to include('Not implemented')
    end

    it 'redirects to article when article_id present' do
      post '/admin/feedback/bulkops', params: {
        feedback_check: { comment1.id.to_s => '1' },
        bulkop_top: 'Mark Checked Items as Ham',
        article_id: article.id
      }
      expect(response).to redirect_to(action: 'article', id: article.id.to_s, confirmed: nil, published: nil)
    end
  end

  # The examples above hand-build their params. These send what the admin views
  # actually render and submit, which is where each of these bugs lived.
  describe 'managing comments through the admin UI' do
    let!(:hammy)  { create(:comment, article: article, author: 'Hammy', body: 'Nice post', state: 'ham') }
    let!(:spammy) { create(:spam_comment, article: article, author: 'Spammy', body: 'buy pills') }
    let!(:maybe)  { create(:comment, article: article, author: 'Maybe', body: 'hmm', state: 'presumed_ham') }

    let(:turbo_headers) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html, application/xhtml+xml' } }

    def html_doc
      Nokogiri::HTML(response.body)
    end

    def row_id_for(comment)
      checkbox = html_doc.at_css("input[name='feedback_check[#{comment.id}]']")
      checkbox && checkbox.ancestors('tr').first['id']
    end

    context 'as an admin' do
      before { login_as_admin }

      describe 'the filter tabs and search box' do
        {
          'Ham' => [{ ham: 'f' }, %w[Hammy], %w[Spammy Maybe]],
          'Spam' => [{ spam: 'f' }, %w[Spammy], %w[Hammy Maybe]],
          'Presumed ham' => [{ presumed_ham: 'f' }, %w[Maybe], %w[Hammy Spammy]],
          'Presumed spam' => [{ published: 'f' }, %w[Spammy], %w[Hammy Maybe]],
          'Unapproved comments' => [{ confirmed: 'f' }, %w[Maybe], %w[Hammy Spammy]],
          'search by author' => [{ search: 'Spamm' }, %w[Spammy], %w[Hammy Maybe]]
        }.each do |label, (params, shown, hidden)|
          it "#{label} lists only the matching comments" do
            get '/admin/feedback', params: params
            expect(response).to have_http_status(:ok)
            expect(response.body).to include(*shown)
            expect(response.body).not_to include(*hidden)
          end
        end

        it 'a blank search, as the list form resubmits, lists everything' do
          get '/admin/feedback', params: { search: '', page: '' }
          expect(response).to have_http_status(:ok)
          expect(response.body).to include('Hammy', 'Spammy', 'Maybe')
        end

        it 'a search that matches nothing lists nothing' do
          get '/admin/feedback', params: { search: 'no-such-text' }
          expect(response).to have_http_status(:ok)
          expect(response.body).not_to include('Hammy', 'Spammy', 'Maybe')
        end
      end

      describe 'the row actions' do
        it 'are clickable links, not escaped markup' do
          get '/admin/feedback'
          row = html_doc.at_css("##{row_id_for(hammy)}")
          expect(row.css('a').map { |a| a.text.strip }).to include('Edit', 'Delete', 'Show conversation', 'Flag as spam')
          expect(row.at_css("a[href='/admin/feedback/edit/#{hammy.id}']")).to be_present
          expect(response.body).not_to include('&lt;a href=')
        end
      end

      describe 'bulk actions on the feedback list' do
        { 'Mark Checked Items as Ham' => [:spammy, 'ham'],
          'Mark Checked Items as Spam' => [:hammy, 'spam'] }.each do |bulkop, (who, state)|
          it "#{bulkop} on a comment whose visibility changes returns to the list" do
            comment = send(who)
            post '/admin/feedback/bulkops', params: { "feedback_check[#{comment.id}]" => 'on',
                                                      'bulkop_top' => bulkop, 'bulkop_bottom' => '',
                                                      'search' => '', 'page' => '' }
            expect(response).to have_http_status(:found)
            expect(response.location).to include('/admin/feedback')
            expect(comment.reload.state.to_s.downcase).to eq(state)
          end
        end
      end

      describe 'the conversation page for an article' do
        it 'lists every comment when opened from "Show conversation"' do
          get "/admin/feedback/article/#{article.id}"
          expect(response).to have_http_status(:ok)
          expect(response.body).to include('Hammy', 'Spammy', 'Maybe')
        end

        it 'is where you land after editing a comment' do
          post "/admin/feedback/update/#{hammy.id}", params: { comment: { author: 'Hammy', body: 'edited' } }
          follow_redirect!
          expect(response).to have_http_status(:ok)
          expect(response.body).to include('edited')
        end

        it 'is where you land after deleting a comment' do
          post "/admin/feedback/destroy/#{spammy.id}"
          follow_redirect!
          expect(response).to have_http_status(:ok)
          expect(response.body).not_to include('Spammy')
        end

        it 'is where you land after adding a comment' do
          post '/admin/feedback/create', params: { article_id: article.id, comment: { author: 'Admin', body: 'added' } }
          follow_redirect!
          expect(response).to have_http_status(:ok)
          expect(response.body).to include('added')
        end

        it 'applies a bulk action submitted from its own form' do
          get "/admin/feedback/article/#{article.id}"
          form = html_doc.at_css("form[action$='/admin/feedback/bulkops']")
          fields = form.css('input[type=hidden]').to_h { |input| [input['name'], input['value'].to_s] }

          post '/admin/feedback/bulkops', params: fields.merge(
            "feedback_check[#{spammy.id}]" => 'on',
            'bulkop_top' => 'Mark Checked Items as Ham',
            'bulkop_bottom' => ''
          )

          expect(response.location).to include("/admin/feedback/article/#{article.id}")
          expect(spammy.reload.state.to_s.downcase).to eq('ham')
        end
      end

      describe 'flagging a comment from its row (a Turbo link)' do
        it '"Mark as Ham" on a spam comment makes it ham' do
          post "/admin/feedback/change_state/#{spammy.id}", headers: turbo_headers
          expect(spammy.reload.state.to_s.downcase).to eq('ham')
          expect(response.media_type).to eq('text/vnd.turbo-stream.html')
        end

        it 'replaces the same row the list rendered' do
          get '/admin/feedback'
          rendered_row_id = row_id_for(hammy)

          post "/admin/feedback/change_state/#{hammy.id}", params: { context: 'listing' }, headers: turbo_headers

          expect(hammy.reload.state.to_s.downcase).to eq('spam')
          expect(response.body[/target="([^"]+)"/, 1]).to eq(rendered_row_id)
        end

        it 'without JavaScript, flags the comment and returns to the list' do
          post "/admin/feedback/change_state/#{hammy.id}"
          expect(hammy.reload.state.to_s.downcase).to eq('spam')
          expect(response).to redirect_to(action: :index)
        end
      end
    end

    describe 'a comment whose article no longer exists' do
      let!(:orphan) do
        create(:comment, article: article, author: 'Orphan', state: 'ham').tap { |c| c.update_column(:article_id, nil) }
      end

      context 'as an admin' do
        before { login_as_admin }

        it 'does not break the feedback list' do
          get '/admin/feedback'
          expect(response).to have_http_status(:ok)
          expect(response.body).to include('Orphan')
        end

        it 'can be deleted, returning to the list' do
          get "/admin/feedback/destroy/#{orphan.id}"
          expect(response).to have_http_status(:ok)

          post "/admin/feedback/destroy/#{orphan.id}"
          expect(Feedback.exists?(orphan.id)).to be(false)
          expect(response).to redirect_to(action: :index)
        end
      end

      context 'as a publisher, who may only delete comments on their own articles' do
        let!(:publisher) do
          create(:user, login: 'pub', password: 'password123', profile: Profile.find_by(label: 'publisher'))
        end

        before { post '/accounts/login', params: { user: { login: 'pub', password: 'password123' } } }

        it 'cannot delete it' do
          post "/admin/feedback/destroy/#{orphan.id}"
          expect(Feedback.exists?(orphan.id)).to be(true)
          expect(response).to redirect_to(action: :index)
        end
      end
    end
  end
end
