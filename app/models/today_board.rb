# Plain Ruby object that builds the "today" screen for one or more salons.
class TodayBoard
  Row = Struct.new(:appointment, :staff_name, :customer_name, :service_names,
                   :starts_at, :ends_at, :state, keyword_init: true)
  Staff = Struct.new(:name, :salon_name, :state, :busy_until, keyword_init: true)

  # Order of the cards: running ones on top, finished ones at the bottom.
  ORDER = { active: 0, upcoming: 1, pending: 2, missed: 3, completed: 4, no_show: 5 }.freeze

  # Same rules as SalonOwner::AppointmentsController#complete.
  # Returns what is still missing; an empty list means it can be completed.
  def self.completion_blockers(appointment)
    blockers = []
    blockers << "attendance" unless appointment.attendance_status == "attended"
    blockers << "payment" unless appointment.payment_status == "paid"
    blockers
  end

  attr_reader :salons, :now

  def initialize(salons, now: Time.zone.now)
    @salons = Array(salons)
    @now = now
  end

  def rows
    @rows ||= begin
      real = appointments.map { |a| build_row(a) }
                         .sort_by { |r| [ORDER[r.state], r.starts_at] }
      real.presence || [demo_row]
    end
  end

  # Left panel: the next customers who have not started yet.
  def next_up(limit = 3)
    rows.select { |r| %i[upcoming pending].include?(r.state) && r.starts_at > now }
        .sort_by(&:starts_at)
        .first(limit)
  end

  # Grows and shrinks with the number of active staff members.
  def staff
    active_staff.includes(:staff_working_hours, :salon).map do |member|
      busy = rows.select { |r| r.state == :active && r.appointment.staff_member_id == member.id }
      Staff.new(name: member.name, salon_name: member.salon.name, state: staff_state(member, busy), busy_until: busy.map(&:ends_at).max)
    end
  end

  private

  def active_staff
    StaffMember.where(salon_id: salons.map(&:id), active: true).order(:salon_id, :id)
  end

  # Shown only when there are no bookings today. It is never saved to the database.
  def demo_row
    starts = now.beginning_of_hour + 1.hour
    Row.new(
      appointment: nil,
      staff_name: active_staff.first&.name || "Staff name",
      customer_name: "Demo customer",
      service_names: "Sample booking (not real)",
      starts_at: starts,
      ends_at: starts + 30.minutes,
      state: :demo
    )
  end

  def appointments
    Appointment
         .where(salon_id: salons.map(&:id), appointment_at: now.all_day)
         .where.not(status: "cancelled")
         .where.not(approval_status: "rejected")
         .includes(:salon, :user, :staff_member, :service, appointment_services: :service)
         .to_a
  end

  def build_row(a)
    Row.new(
      appointment: a,
      staff_name: a.staff_member&.name || "Any staff",
      customer_name: a.user.name,
      service_names: a.service_names.join(", "),
      starts_at: a.appointment_at.in_time_zone,
      ends_at: a.ends_at.in_time_zone,
      state: state_for(a)
    )
  end

  # A confirmed booking stays "active" until it is completed, even if it runs over.
  def state_for(a)
    return :completed if a.status == "completed"
    return :no_show if a.attendance_status == "no_show"

    if a.status == "pending" || a.approval_status == "pending"
      return a.ends_at <= now ? :missed : :pending
    end

    a.appointment_at <= now ? :active : :upcoming
  end

  def staff_state(member, busy)
    return :busy if busy.any?
    return :no_hours if member.staff_working_hours.empty?

    opens_at, closes_at = member.working_window_on(now.to_date)
    opens_at && now >= opens_at && now < closes_at ? :free : :off
  end
end
