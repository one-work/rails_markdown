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

    def client
      return @client if defined? @client
      pem = ENV.fetch('GITHUB_PRIVATE_KEY').gsub('\\n', "\n")
      private_key = OpenSSL::PKey::RSA.new(pem)

      now = Time.now.to_i
      jwt = JWT.encode(
        {
          iat: now - 60,        # 往前 60 秒，容忍时钟偏差
          exp: now + 9 * 60,    # 最长不得超过 10 分钟
          iss: client_id
        },
        private_key,
        'RS256'
      )
      @client = Octokit::Client.new(bearer_token: jwt)
    end

    def get_token(repo = 'one-work/template')
      insts = client.list_app_installations
      inst = insts.find { |i| i.account.login == repo.split('/').first }
      r = client.create_app_installation_access_token(inst.id)

      "https://x-access-token:#{r.token}@github.com/#{repo}.git"
    end

  end
end
