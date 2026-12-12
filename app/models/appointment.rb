class Appointment < ApplicationRecord
  belongs_to :user
  belongs_to :salon
  belongs_to :service
  belongs_to :staff_member, optional: true

  has_many :appointment_services, dependent: :destroy
  has_many :booked_services, through: :appointment_services, source: :service
  has_one :review, dependent: :destroy

  STATUSES = %w[pending confirmed cancelled completed].freeze
  APPROVAL_STATUSES = %w[pending approved rejected].freeze
  ATTENDANCE_STATUSES = %w[not_marked attended no_show].freeze
  PAYMENT_STATUSES = %w[unpaid paid refunded].freeze

  # Appointments that occupy staff time (pending + confirmed).
  scope :blocking, -> { where(status: Booking::BLOCKING_STATUSES) }

  validates :appointment_at, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :approval_status, inclusion: { in: APPROVAL_STATUSES }
  validates :attendance_status, inclusion: { in: ATTENDANCE_STATUSES }
  validates :payment_status, inclusion: { in: PAYMENT_STATUSES }

  before_validation :set_ends_at

  validate :appointment_must_be_in_future, on: :create
  validate :service_must_belong_to_salon
  validate :salon_must_be_open, on: :create

  # Total minutes of all booked services (falls back to the single service).
  def total_duration_minutes
    items = appointment_services.to_a
    items.any? ? items.sum { |item| item.duration.to_i } : service&.duration.to_i
  end

  # The booked services' names, for calendars and emails.
  def service_names
    names = appointment_services.map { |item| item.service&.name }.compact
    names = [ service&.name ].compact if names.empty?
    names
  end

  private

  # Keep ends_at in step with the start time and booked services.
  def set_ends_at
    return if appointment_at.blank?
    return unless ends_at.blank? || appointment_at_changed?

    self.ends_at = appointment_at + total_duration_minutes.minutes
  end

  def appointment_must_be_in_future
    return if appointment_at.blank?
    return if appointment_at > Time.current

    errors.add(:appointment_at, "must be in the future")
  end

  def service_must_belong_to_salon
    return if service.blank? || salon.blank?
    return if service.salon_id == salon_id

    errors.add(:service, "must belong to the selected salon")
  end

  def salon_must_be_open
    errors.add(:salon, "is no longer available") if salon&.deleted_at?
  end
end
