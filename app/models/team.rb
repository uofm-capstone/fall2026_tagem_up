require "uri"

class Team < ApplicationRecord
  belongs_to :semester
  has_many :student_teams, dependent: :destroy
  has_many :students, through: :student_teams

  validates :name, presence: true
  # Possible for there to be multiple same team name - go by semester
  validates :name, uniqueness: {
    scope: :semester_id,
    message: "already exists for this semester"
  }

  before_validation :normalize_client_notes_url,
                    if: :will_save_change_to_client_notes_url?

  validate :valid_client_notes_url,
           if: :will_save_change_to_client_notes_url?

  before_save :track_client_notes_update,
              if: :will_save_change_to_client_notes_url?

  private

  def normalize_client_notes_url
    self.client_notes_url = client_notes_url.to_s.strip.presence
  end

  def valid_client_notes_url
    return if client_notes_url.blank?

    uri = URI.parse(client_notes_url)

    unless uri.is_a?(URI::HTTP) && uri.host.present? && uri.userinfo.nil?
      errors.add(:client_notes_url, "must be a valid HTTP or HTTPS URL")
    end
  rescue URI::InvalidURIError
    errors.add(:client_notes_url, "must be a valid HTTP or HTTPS URL")
  end

  def track_client_notes_update
    self.client_notes_updated_at = Time.current
  end
end
