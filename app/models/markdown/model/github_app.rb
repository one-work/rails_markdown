module Markdown
  module Model::GithubApp
    extend ActiveSupport::Concern

    included do
      attribute :name, :string
      attribute :client_id, :string
      attribute :client_secret, :string
      attribute :state, :string, default: -> { SecureRandom.alphanumeric(32) }

      belongs_to :organ, class_name: 'Org::Organ', optional: true

      has_many :github_users, class_name: 'Auth::GithubUser', primary_key: :client_id, foreign_key: :appid
    end

    def oauth2_url(scope: 'user,repo,gist', **url_options)
      url_options.with_defaults!(
        controller: '/oauth',
        action: 'github'
      )
      h = {
        client_id: client_id,
        redirect_uri: Rails.app.routes.url_for(**url_options),
        scope: scope,
        state: state
      }
      logger.debug "\e[35m  App Oauth2: #{h}  \e[0m"
      "https://github.com/login/oauth/authorize?#{h.to_query}"
    end

    def generate_github_user(code, user_id:)
      result = HTTPX.plugin(:'proxy/ssh').with_proxy(**Rails.app.credentials[:proxy].deep_dup).with(headers: { 'Accept' => 'application/json' }).post(
        'https://github.com/login/oauth/access_token',
        json: {
          client_id: client_id,
          client_secret: client_secret,
          code: code
        }
      )
      r = result.json
      logger.debug "\e[35m  Github App Generate User: #{r['access_token']}  \e[0m"

      client = Octokit::Client.new access_token: r['access_token']
      user_info = client.user
      logger.debug "\e[35m  Github App info: #{user_info.to_h}  \e[0m"

      github_user = github_users.find_or_initialize_by(uid: user_info['node_id'].presence || user_info['id'])
      github_user.access_token = r['access_token']
      github_user.name = user_info['name']
      github_user.user_id = user_id
      github_user.save!
    end

  end
end
