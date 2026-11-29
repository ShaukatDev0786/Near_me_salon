module Booking
  # Read-only availability calculator for one salon and one total duration.
  #
  # It loads the salon's active staff (with working hours) and all blocking
  # appointments for the booking window once, then answers calendar and slot
  # questions from memory, so a whole month costs two queries.
  #
  #   availability = Booking::Availability.new(salon: salon, duration: 50)
  #   availability.month_payload(Date.new(2026, 12, 1))
  #   availability.day_payload(Date.new(2026, 12, 3))
  class Availability
    def initialize(salon:, duration:, now: Time.current)
      @salon    = salon
      @duration = duration.to_i
      @now      = now
      @staff    = salon.staff_members.where(active: true)
                       .includes(:staff_working_hours).order(:id).to_a
    end

    def today
      @today ||= @now.in_time_zone.to_date
    end

    def max_date
      @max_date ||= today + (Booking::BOOKING_WINDOW_DAYS - 1)
    end

    def within_window?(date)
      date >= today && date <= max_date
    end

    # { days: { "2026-12-01" => { status: "available" | "partial" | "full" | "closed", free: 7 } }, ... }
    # Dates outside the booking window are simply left out.
    def month_payload(month_start)
      first = [ month_start.beginning_of_month, today ].max
      last  = [ month_start.end_of_month, max_date ].min

      days = {}
      (first..last).each { |date| days[date.iso8601] = day_summary(date) } if first <= last

      { days: days, today: today.iso8601, max_date: max_date.iso8601 }
    end

    # Bookable start times for one date ("any staff"), plus every working staff
    # member with ALL their slots marked free or booked, so the page can show
    # who is available when.
    def day_payload(date)
      return { date: date.iso8601, staff: [], slots: [] } unless within_window?(date)

      map = slot_map(date)

      slots = map.sort.filter_map do |start, free_staff_ids|
        next if free_staff_ids.empty?

        { start: start.iso8601, label: start.strftime("%I:%M %p"), staff_ids: free_staff_ids }
      end

      staff = @staff.filter_map do |member|
        starts = slot_starts(member, date)
        next if starts.empty?

        { id: member.id,
          name: member.name,
          slots: starts.map { |start| { start: start.iso8601, label: start.strftime("%I:%M %p"), free: free?(member, start) } } }
      end

      { date: date.iso8601, staff: staff, slots: slots }
    end

    # { status: "available" | "partial" | "full" | "closed", free: number of free start times }
    def day_summary(date)
      map = slot_map(date)
      free_count = map.count { |_start, ids| ids.any? }

      status =
        if map.empty? then :closed
        elsif free_count.zero? then :full
        elsif free_count < map.size then :partial
        else :available
        end

      { status: status.to_s, free: free_count }
    end

    # :closed (nobody works / nothing left today), :full, :partial or :available
    def day_status(date)
      map = slot_map(date)
      return :closed if map.empty?

      free_count = map.count { |_start, ids| ids.any? }
      return :full if free_count.zero?

      free_count < map.size ? :partial : :available
    end

    private

    # { start_time => [ids of staff free at that time] } for every possible
    # slot (free or not) on the date, so callers can tell "closed" from "full".
    def slot_map(date)
      map = Hash.new { |hash, key| hash[key] = [] }

      @staff.each do |staff|
        slot_starts(staff, date).each do |start|
          map[start] # register the slot even if nobody is free
          map[start] << staff.id if free?(staff, start)
        end
      end

      map
    end

    # Starts on the interval grid where the WHOLE duration fits before closing.
    def slot_starts(staff, date)
      window = staff.working_window_on(date)
      return [] unless window

      opens_at, closes_at = window
      duration = @duration.minutes
      starts = []
      time = opens_at

      while time + duration <= closes_at
        starts << time if time > @now
        time += Booking::SLOT_INTERVAL_MINUTES.minutes
      end

      starts
    end

    def free?(staff, start)
      finish = start + @duration.minutes
      buffer = Booking::BUFFER_MINUTES.minutes

      busy_times(staff.id).none? do |busy_start, busy_end|
        busy_start < finish + buffer && busy_end > start - buffer
      end
    end

    def busy_times(staff_id)
      @busy ||= load_busy
      @busy.fetch(staff_id, [])
    end

    def load_busy
      return {} if @staff.empty?

      Appointment.blocking
                 .where(staff_member_id: @staff.map(&:id))
                 .where("appointment_at < ? AND ends_at > ?",
                        (max_date + 2).beginning_of_day, (today - 1).beginning_of_day)
                 .pluck(:staff_member_id, :appointment_at, :ends_at)
                 .group_by(&:first)
                 .transform_values { |rows| rows.map { |_id, start, finish| [ start, finish ] } }
    end
  end
end
