# frozen_string_literal: true

module Decidim
  module Valid
    module SessionPolicy
      def self.required?(user)
        user.is_a?(Decidim::User) && user.admin? && Decidim::Valid.admin_certificate_login_required
      end

      def self.proof_for(user, raw_data)
        return unless raw_data && Authentication.certificate?(raw_data)
        return unless user.identities.exists?(organization: user.organization, provider: Authentication::PROVIDER, uid: raw_data[:uid])

        { "user_id" => user.id, "organization_id" => user.decidim_organization_id, "uid" => raw_data[:uid] }
      end

      def self.enforce!(user, warden, options)
        return unless options[:scope] == :user && user.is_a?(Decidim::User)

        scoped_session = warden.session(:user)
        scoped_session[Authentication::SESSION_KEY] = proof_for(user, warden.env[Authentication::REQUEST_KEY]) unless options[:event] == :fetch
        return unless required?(user)
        return if certificate_session?(user, scoped_session, warden.env["decidim.current_organization"])

        Rails.logger.warn("Certificate authentication required for administrator #{user.id}")
        warden.logout(:user)
        # Continue public reauthentication anonymously, without the old session.
        return if options[:event] == :fetch && authentication_request?(warden.env)

        throw :warden, scope: :user, message: :valid_certificate_required
      end

      def self.authentication_request?(environment)
        controller = environment.dig("action_dispatch.request.path_parameters", :controller)
        %w(decidim/devise/omniauth_registrations decidim/valid/identity_links).include?(controller)
      end

      def self.certificate_session?(user, scoped_session, organization)
        proof = scoped_session[Authentication::SESSION_KEY]
        proof.is_a?(Hash) && proof["user_id"] == user.id &&
          proof["organization_id"] == user.decidim_organization_id &&
          proof["organization_id"] == organization&.id &&
          user.identities.exists?(organization: user.organization, provider: Authentication::PROVIDER, uid: proof["uid"])
      end

      private_class_method :authentication_request?, :certificate_session?
    end

    module SignInProtection
      def sign_in(resource_or_scope, *args)
        user = args.first.is_a?(Decidim::User) ? args.first : resource_or_scope
        return super unless user.is_a?(Decidim::User)

        options = args.extract_options!
        # Run the authentication hooks even when Devise already has this user.
        options[:force] = true
        warden.set_user(user, options.merge(scope: :user, event: :authentication)) if options[:bypass]
        super(resource_or_scope, *args, options)
      end

      def bypass_sign_in(user, scope: nil)
        if user.is_a?(Decidim::User)
          if warden.user(scope: :user, run_callbacks: false) == user
            SessionPolicy.enforce!(user, warden, scope: :user, event: :fetch)
          else
            warden.set_user(user, scope: :user, event: :authentication)
          end
        end
        super
      end
    end
  end
end
