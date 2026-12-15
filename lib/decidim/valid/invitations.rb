# frozen_string_literal: true

module Decidim
  module Valid
    module Invitations
      def update
        super do |user|
          next unless SessionPolicy.required?(user) && user.errors.empty? && user.invitation_accepted?

          if user.identities.exists?(provider: Authentication::PROVIDER)
            redirect_to decidim.new_user_session_path, notice: I18n.t("decidim.valid.errors.certificate_required")
          else
            user.with_lock do
              session[IdentityLink::SESSION_KEY] = IdentityLink.approve_user!(user)
            end
            redirect_to decidim.authenticate_valid_identity_link_path
          end
          return
        end
      end
    end

    module LinkingStrategy
      def request_phase
        if request.params.has_key?("identity_link_token")
          session.delete(IdentityLink::SESSION_KEY)
          organization = Decidim::Organization.find_by(host: request.host)
          raise AuthenticationError, "restart" unless organization

          session[IdentityLink::SESSION_KEY] = IdentityLink.approve!(request.params["identity_link_token"], organization)
        end
        super
      rescue AuthenticationError => e
        session.delete(IdentityLink::SESSION_KEY)
        Rails.logger.warn("VÀLid identity linking rejected: #{e.message}")
        ActionDispatch::Request.new(env).flash[:alert] = I18n.t("decidim.valid.errors.#{e.message}")
        redirect Decidim::Core::Engine.routes.url_helpers.new_valid_identity_link_path
      end

      def authorize_params
        super.tap do |parameters|
          pending = session[IdentityLink::SESSION_KEY]
          pending["oauth_state"] = parameters[:state] if pending.is_a?(Hash)
        end
      end
    end
  end
end
