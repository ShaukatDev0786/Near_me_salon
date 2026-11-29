class StaffMember < ApplicationRecord
  belongs_to :salon

  has_many :staff_working_hours, dependent: :destroy
  has_many :appointments, dependent: :nullify

  validates :name, presence: true
  validates :active, inclusion: { in: [ true, false ] }

  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }

  # [opens_at, closes_at] (Time.zone times) for the given date, or nil when the
  # staff member does not work that day. Uses the loaded working hours, so it
  # is cheap when the association is preloaded.
  def working_window_on(date)
    hours = staff_working_hours.detect { |h| h.day_of_week == date.wday }

    return nil if hours.nil? || hours.day_off?
    return nil if hours.opens_at.nil? || hours.closes_at.nil?

    [
      Time.zone.local(date.year, date.month, date.day, hours.opens_at.hour, hours.opens_at.min),
      Time.zone.local(date.year, date.month, date.day, hours.closes_at.hour, hours.closes_at.min)
    ]
  end

  # Can this staff member take an appointment of +duration_minutes+ starting
  # at +start_time+?
  #
  #  * must be active and working that day
  #  * the WHOLE appointment must fit inside working hours
  #  * the start must sit on the slot grid (Booking::SLOT_INTERVAL_MINUTES)
  #  * no overlap with a pending/confirmed appointment, keeping the buffer
  def bookable_at?(start_time, duration_minutes, ignore_appointment_id: nil)
    return false unless active?
    return false if start_time.blank? || duration_minutes.to_i <= 0

    start_time = start_time.in_time_zone
    end_time   = start_time + duration_minutes.to_i.minutes

    window = working_window_on(start_time.to_date)
    return false unless window

    opens_at, closes_at = window
    return false if start_time < opens_at || end_time > closes_at
    return false unless (((start_time - opens_at) / 60).round % Booking::SLOT_INTERVAL_MINUTES).zero?

    !conflicting_appointments(start_time, end_time, ignore_appointment_id).exists?
  end

  # Kept for older callers.
  def available_for?(start_time, duration_minutes)
    bookable_at?(start_time, duration_minutes)
  end

  private

  def conflicting_appointments(start_time, end_time, ignore_appointment_id)
    buffer = Booking::BUFFER_MINUTES.minutes

    scope = appointments.blocking
                        .where("appointment_at < ? AND ends_at > ?", end_time + buffer, start_time - buffer)
    scope = scope.where.not(id: ignore_appointment_id) if ignore_appointment_id
    scope
  end
end
