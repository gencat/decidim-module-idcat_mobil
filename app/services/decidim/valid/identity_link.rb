# frozen_string_literal: true

module Decidim
  module Valid
    class IdentityLink
      DATA_KEY = "valid_identity_link"
      SESSION_KEY = "decidim.valid.identity_link"

      def self.issue!(user)
        user.with_lock do
          return unless eligible?(user)
          return if user.identities.exists?(provider: Authentication::PROVIDER)
          return if user.extended_data.dig(DATA_KEY, "issued_at").to_i > 1.minute.ago.to_i

          token = SecureRandom.urlsafe_base64(32)
          user.update!(extended_data: user.extended_data.merge(DATA_KEY => {
                                                                 "mailbox_digest" => digest(token),
                                                                 "email_digest" => digest(user.email),
                                                                 "issued_at" => Time.current.to_i
                                                               }))
          verifier.generate({ "user_id" => user.id, "token" => token }, purpose: DATA_KEY, expires_in: Authentication::LIFETIME)
        end
      end

      def self.mailbox_user(token, organization)
        return unless token.is_a?(String) && token.bytesize <= 2048

        payload = verifier.verified(token, purpose: DATA_KEY)
        return unless payload.is_a?(Hash)

        user = organization.users.find_by(id: payload["user_id"])
        return unless eligible?(user)

        state = user.extended_data[DATA_KEY]
        return unless state.is_a?(Hash) && Authentication.fresh?(state["issued_at"]) &&
                      state["email_digest"] == digest(user.email) &&
                      state["mailbox_digest"] == digest(payload["token"].to_s)

        user
      end

      def self.approve!(token, organization)
        user = mailbox_user(token, organization)
        raise AuthenticationError, "restart" unless user

        user.with_lock do
          raise AuthenticationError, "restart" unless mailbox_user(token, organization)

          approve_user!(user)
        end
      end

      def self.approve_user!(user)
        raise AuthenticationError, "restart" unless eligible?(user)
        raise AuthenticationError, "identity_conflict" if user.identities.exists?(provider: Authentication::PROVIDER)

        approval = SecureRandom.urlsafe_base64(32)
        now = Time.current.to_i
        user.update!(extended_data: user.extended_data.merge(DATA_KEY => {
                                                               "approval_digest" => digest(approval), "email_digest" => digest(user.email), "approved_at" => now
                                                             }))
        { "user_id" => user.id, "organization_id" => user.decidim_organization_id, "approval" => approval, "approved_at" => now }
      end

      def self.complete!(pending, raw_data, organization)
        raise AuthenticationError, "restart" unless valid_pending?(pending, raw_data, organization)

        user = organization.users.find_by(id: pending["user_id"])
        raise AuthenticationError, "restart" unless user

        user.with_lock do
          raise AuthenticationError, "restart" unless valid_approval?(user, pending, organization)
          if user.identities.exists?(provider: Authentication::PROVIDER) ||
             Decidim::Identity.exists?(organization:, provider: Authentication::PROVIDER, uid: raw_data[:uid])
            raise AuthenticationError, "identity_conflict"
          end

          user.identities.create!(organization:, provider: Authentication::PROVIDER, uid: raw_data[:uid])
          user.update!(extended_data: user.extended_data.except(DATA_KEY))
        end
        user
      rescue ActiveRecord::RecordNotUnique
        raise AuthenticationError, "identity_conflict"
      rescue ActiveRecord::RecordInvalid => e
        raise unless e.record.is_a?(Decidim::Identity) && e.record.errors.of_kind?(:uid, :taken)

        raise AuthenticationError, "identity_conflict"
      end

      def self.eligible?(user)
        user.present? && user.admin? && !user.blocked? && !user.deleted? && !user.invited_to_sign_up?
      end

      def self.digest(value)
        Digest::SHA256.hexdigest(value)
      end

      def self.verifier
        Rails.application.message_verifier(DATA_KEY)
      end

      def self.valid_pending?(pending, raw_data, organization)
        pending.is_a?(Hash) && Authentication.certificate?(raw_data) &&
          pending["organization_id"] == organization.id && Authentication.fresh?(pending["approved_at"])
      end

      def self.valid_approval?(user, pending, organization)
        state = user.extended_data[DATA_KEY]
        eligible?(user) && user.organization == organization &&
          state.is_a?(Hash) && Authentication.fresh?(state["approved_at"]) &&
          state["approved_at"] == pending["approved_at"] &&
          state["email_digest"] == digest(user.email) &&
          state["approval_digest"] == digest(pending["approval"].to_s)
      end

      private_class_method :valid_pending?, :valid_approval?
    end
  end
end
