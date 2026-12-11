# frozen_string_literal: true

module Decidim
  module Valid
    module OmniauthRegistrations
      def create
        if valid_provider_request?
          prepare_valid_evidence!
          return complete_valid_identity_link if session[IdentityLink::SESSION_KEY]

          request.env[Authentication::REQUEST_KEY] = @valid_raw_data
        elsif oauth_hash.present?
          session.delete(:verified_email) if session.delete(Authentication::PENDING_KEY)
        end

        super
        if valid_provider_request? && response.redirect?
          session.delete(Authentication::PENDING_KEY)
          session.delete(:verified_email)
        end
      rescue AuthenticationError => e
        session.delete(Authentication::PENDING_KEY)
        session.delete(IdentityLink::SESSION_KEY)
        session.delete(:verified_email)
        Rails.logger.warn("VÀLid authentication rejected: #{e.message}")
        redirect_to decidim.new_user_session_path, alert: I18n.t("decidim.valid.errors.#{e.message}")
      end

      private

      def valid_provider_request?
        provider = oauth_hash.present? ? oauth_hash[:provider] : params.dig(:user, :provider)
        provider.to_s == Authentication::PROVIDER
      end

      def prepare_valid_evidence!
        if oauth_hash[:provider].to_s == Authentication::PROVIDER
          @valid_raw_data = Authentication.raw_data(oauth_hash)
          session[:verified_email] = oauth_hash.dig(:info, :email).presence
          session[Authentication::PENDING_KEY] = {
            "organization_id" => current_organization.id,
            "captured_at" => Time.current.to_i,
            "raw_data" => @valid_raw_data.deep_stringify_keys
          }
        else
          pending = session[Authentication::PENDING_KEY]
          submitted = params.require(:user)
          signature = Decidim::OmniauthRegistrationForm.create_signature(submitted[:provider], submitted[:uid])
          unless pending.is_a?(Hash) && Authentication.fresh?(pending["captured_at"]) &&
                 pending["organization_id"] == current_organization.id &&
                 pending.dig("raw_data", "provider") == submitted[:provider] &&
                 pending.dig("raw_data", "uid") == submitted[:uid] &&
                 ActiveSupport::SecurityUtils.secure_compare(signature, submitted[:oauth_signature].to_s)
            raise AuthenticationError, "restart"
          end

          @valid_raw_data = pending.fetch("raw_data").deep_symbolize_keys
        end
        raise AuthenticationError, "invalid_authentication" unless Authentication.valid?(@valid_raw_data)
      end

      def user_params_from_oauth_hash
        original = super
        return original unless @valid_raw_data

        submitted = original || params.require(:user).permit(
          :provider, :uid, :name, :nickname, :email, :oauth_signature, :tos_agreement, :newsletter
        ).to_h.symbolize_keys
        submitted.merge(raw_data: @valid_raw_data)
      end

      def verified_email
        return super unless @valid_raw_data

        session[:verified_email]
      end

      def complete_valid_identity_link
        pending = session.fetch(IdentityLink::SESSION_KEY)
        unless oauth_hash[:provider].to_s == Authentication::PROVIDER &&
               pending["oauth_state"].present? &&
               ActiveSupport::SecurityUtils.secure_compare(pending["oauth_state"], params[:state].to_s)
          raise AuthenticationError, "restart"
        end

        user = IdentityLink.complete!(pending, @valid_raw_data, current_organization)
        request.env[Authentication::REQUEST_KEY] = @valid_raw_data
        session.delete(IdentityLink::SESSION_KEY)
        session.delete(Authentication::PENDING_KEY)
        session.delete(:verified_email)
        identity = user.identities.find_by!(provider: Authentication::PROVIDER, uid: @valid_raw_data[:uid])
        OnOmniauthRegistrationListener.on_omniauth_registration(
          user_id: user.id, identity_id: identity.id, provider: identity.provider, uid: identity.uid, raw_data: @valid_raw_data
        )
        if user.active_for_authentication?
          sign_in_and_redirect user, event: :authentication
        else
          user.resend_confirmation_instructions unless user.confirmed?
          redirect_to decidim.new_user_session_path, notice: I18n.t("devise.registrations.signed_up_but_unconfirmed")
        end
      end
    end
  end
end
