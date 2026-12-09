defmodule Authx.Oauth.Resources.Client do
  use Ash.Resource,
    otp_app: :authx,
    domain: Authx.Oauth.Domain,
    data_layer: AshPostgres.DataLayer,
    extensions: [
      AshAuthentication.Oauth2Server.ClientResource,
      AshJsonApi.Resource,
      AshAdmin.Resource
    ],
    # The primary read action intentionally carries the
    # HideDisabledFromProtocol preparation: it must apply to `Ash.get` calls
    # made by the protocol, which read through the primary action.
    primary_read_warning?: false,
    authorizers: [Ash.Policy.Authorizer]

  admin do
    table_columns [:client_name, :redirect_uris, :scope, :last_used_at, :updated_at]
  end

  json_api do
    type "client"

    routes do
      base("/clients")

      index :read do
        default_fields([
          :client_name,
          :redirect_uris,
          :grant_types,
          :response_types,
          :token_endpoint_auth_method,
          :scope,
          :disabled_at,
          :last_used_at,
          :inserted_at,
          :updated_at
        ])
      end

      get :read do
        default_fields([
          :client_name,
          :redirect_uris,
          :grant_types,
          :response_types,
          :token_endpoint_auth_method,
          :scope,
          :disabled_at,
          :last_used_at,
          :inserted_at,
          :updated_at
        ])
      end

      get :by_name do
        route("/by-name/:client_name")

        default_fields([
          :client_name,
          :redirect_uris,
          :grant_types,
          :response_types,
          :token_endpoint_auth_method,
          :scope,
          :disabled_at,
          :last_used_at,
          :inserted_at,
          :updated_at
        ])
      end

      patch :disable do
        route("/:id/disable")

        default_fields([
          :client_name,
          :redirect_uris,
          :grant_types,
          :response_types,
          :token_endpoint_auth_method,
          :scope,
          :disabled_at,
          :inserted_at,
          :updated_at
        ])
      end

      patch :enable do
        route("/:id/enable")

        default_fields([
          :client_name,
          :redirect_uris,
          :grant_types,
          :response_types,
          :token_endpoint_auth_method,
          :scope,
          :disabled_at,
          :inserted_at,
          :updated_at
        ])
      end

      post :register do
        default_fields([
          :client_name,
          :redirect_uris,
          :grant_types,
          :response_types,
          :token_endpoint_auth_method,
          :scope,
          :disabled_at,
          :inserted_at,
          :updated_at
        ])
      end

      patch :update do
        default_fields([
          :client_name,
          :redirect_uris,
          :grant_types,
          :response_types,
          :token_endpoint_auth_method,
          :scope,
          :disabled_at,
          :inserted_at,
          :updated_at
        ])
      end
    end
  end

  postgres do
    table "oauth_clients"
    repo Authx.Repo
  end

  actions do
    defaults [:destroy]

    # Explicit primary read action so a preparation can hide disabled clients
    # from the OAuth/OIDC protocol without hiding them from the console or
    # `/settings/apps`.
    read :read do
      primary? true

      prepare Authx.Oauth.Preparations.HideDisabledFromProtocol
    end

    read :by_name do
      description "Finds a client by its client_name."

      argument :client_name, :string, allow_nil?: false
      get? true

      filter expr(client_name == ^arg(:client_name))
    end

    create :register do
      description """
      Registers a client owned by the acting developer.

      The owner is always taken from the actor; it is never accepted as input.
      """

      accept [
        :client_name,
        :redirect_uris,
        :grant_types,
        :response_types,
        :token_endpoint_auth_method,
        :scope
      ]

      # 归属先写入，后续校验（重名、白名单）依赖 developer_id。
      change Authx.Oauth.Changes.AssignDeveloperOwner

      # 安全关键项在资源层校验，所有入口（控制台、mix task、API）共用。
      validate Authx.Oauth.Validations.RedirectUris
      validate Authx.Oauth.Validations.SupportedConfig
      validate Authx.Oauth.Validations.UniqueClientName
      validate one_of(:token_endpoint_auth_method, ["none"])
    end

    update :update do
      description """
      Updates a client owned by the acting developer.

      The owner is never accepted as input; only the owning developer can
      update the client.
      """

      require_atomic? false

      accept [
        :client_name,
        :redirect_uris,
        :grant_types,
        :response_types,
        :token_endpoint_auth_method,
        :scope
      ]

      validate Authx.Oauth.Validations.RedirectUris
      validate Authx.Oauth.Validations.SupportedConfig
      validate Authx.Oauth.Validations.UniqueClientName
      validate one_of(:token_endpoint_auth_method, ["none"])
    end

    update :disable do
      description "Disables a client: new authorization and token requests are rejected."

      require_atomic? false
      accept []

      change set_attribute(:disabled_at, &DateTime.utc_now/0)
    end

    update :enable do
      description "Re-enables a disabled client."

      require_atomic? false
      accept []

      change set_attribute(:disabled_at, nil)
    end

    # CIMD 注册会为任意 URL 隐式创建客户端，无法确定开发者归属，因此在
    # 归属模型下不提供。启用 CIMD 前必须先定义其所有权语义。
  end

  policies do
    # OIDC/OAuth 协议交互（授权、令牌、UserInfo）通过认证上下文执行，
    # 不经过开发者控制台；它们的授权由协议校验与资源本身的属性决定。
    bypass AshAuthentication.Checks.AshAuthenticationInteraction do
      authorize_if always()
    end

    # API Key actor 在 API 中只能读取自己 developer 名下的客户端。
    # 普通浏览器会话（/settings/apps）仍可按下面的策略读取客户端元数据。
    policy [AshAuthentication.Checks.UsingApiKey, action_type(:read)] do
      forbid_unless relates_to_actor_via([:developer, :user])
      authorize_if always()
    end

    # 客户端记录不含 secret、token 等凭据，读取放开给任意已认证用户，
    # 以便「已授权应用」页面展示应用名等元数据。匿名访问仍然拒绝。
    # 写操作（注册、修改、删除）不受此策略影响，仍限当前有效开发者且为属主。
    policy action_type(:read) do
      authorize_if actor_present()
    end

    # 客户端只能由当前有效的开发者创建，归属由 actor 决定。
    policy action(:register) do
      authorize_if Authx.Developers.Checks.ActiveDeveloper
    end

    # 只有当前有效且是该客户端属主的开发者可以更新。
    # Web 控制台和 API 的 actor 是 Authx.Accounts.User（Client -> Developer
    # -> User），运维入口和部分测试仍可能传入 Developer struct，因此同时
    # 匹配 developer_id 与 developer.user_id。
    policy action([:update, :disable, :enable]) do
      forbid_unless Authx.Developers.Checks.ActiveDeveloper

      authorize_if expr(developer_id == ^actor(:id) or developer.user_id == ^actor(:id))
    end
  end

  attributes do
    uuid_v7_primary_key :id

    attribute :client_name, :string do
      allow_nil? false
      public? true
    end

    attribute :redirect_uris, {:array, :string} do
      allow_nil? false
      public? true
    end

    attribute :grant_types, {:array, :string} do
      public? true
    end

    attribute :response_types, {:array, :string} do
      public? true
    end

    attribute :token_endpoint_auth_method, :string do
      public? true
    end

    attribute :scope, :string do
      public? true
    end

    attribute :last_used_at, :utc_datetime_usec do
      public? true
    end

    attribute :disabled_at, :utc_datetime_usec do
      public? true
      description "When set, the protocol rejects new authorization and token requests."
    end

    timestamps()
  end

  relationships do
    belongs_to :developer, Authx.Developers.Developer do
      description "The developer that owns this client. Exactly one owner per client."
      allow_nil? false
      attribute_writable? false
      primary_key? false
    end
  end

  calculations do
    calculate :disabled?, :boolean, expr(not is_nil(disabled_at)) do
      public? true
      description "Whether the client is currently disabled."
    end
  end

  identities do
    identity :unique_client_name_per_developer, [:developer_id, :client_name]
  end
end
