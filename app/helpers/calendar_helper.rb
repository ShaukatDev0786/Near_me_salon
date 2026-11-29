module CalendarHelper
  PX_PER_HOUR = 64

  # Complete class strings (Tailwind only generates classes it can see).
  STAFF_COLORS = [
    "bg-sky-100 border-sky-400 text-sky-900",
    "bg-emerald-100 border-emerald-400 text-emerald-900",
    "bg-amber-100 border-amber-400 text-amber-900",
    "bg-rose-100 border-rose-400 text-rose-900",
    "bg-violet-100 border-violet-400 text-violet-900",
    "bg-teal-100 border-teal-400 text-teal-900"
  ].freeze

  UNASSIGNED_COLOR = "bg-slate-100 border-slate-400 text-slate-800".freeze

  # Splits overlapping appointments into side-by-side lanes.
  # Returns [{ appointment:, lane:, lanes: }] where +lanes+ is how many lanes
  # the cluster of overlapping appointments needs.
  def calendar_lanes(appointments)
    clusters = []
    current = []
    cluster_end = nil

    appointments.sort_by(&:appointment_at).each do |appointment|
      if cluster_end && appointment.appointment_at >= cluster_end
        clusters << current
        current = []
        cluster_end = nil
      end

      current << appointment
      cluster_end = [ cluster_end, appointment.ends_at ].compact.max
    end
    clusters << current if current.any?

    clusters.flat_map do |cluster|
      lane_ends = []
      placed = cluster.map do |appointment|
        lane = lane_ends.index { |lane_end| lane_end <= appointment.appointment_at } || lane_ends.size
        lane_ends[lane] = appointment.ends_at
        [ appointment, lane ]
      end

      placed.map { |appointment, lane| { appointment: appointment, lane: lane, lanes: lane_ends.size } }
    end
  end

  # Inline style that positions an appointment block inside a day column.
  def calendar_block_style(appointment, start_hour:, end_hour:, lane: 0, lanes: 1)
    start_minutes = (appointment.appointment_at.hour * 60) + appointment.appointment_at.min - (start_hour * 60)
    length = [ ((appointment.ends_at - appointment.appointment_at) / 60.0), 20 ].max
    max_height = ((end_hour - start_hour) * 60) - start_minutes

    per_minute = PX_PER_HOUR / 60.0
    top = (start_minutes * per_minute).round
    height = ([ length, max_height ].min * per_minute).round
    width = 100.0 / lanes

    "top: #{top}px; height: #{height}px; left: calc(#{(lane * width).round(2)}% + 2px); width: calc(#{width.round(2)}% - 4px);"
  end

  # Visible hour range: 8:00-21:00 by default, widened to fit appointments.
  def calendar_hour_range(appointments, default_start: 8, default_end: 21)
    return [ default_start, default_end ] if appointments.empty?

    first = appointments.map { |a| a.appointment_at.hour }.min
    last = appointments.map { |a| (a.ends_at.in_time_zone.hour + (a.ends_at.in_time_zone.min.positive? ? 1 : 0)) }.max

    [ [ default_start, first ].min, [ default_end, [ last, 24 ].min ].max ]
  end

  def calendar_status_classes(appointment)
    case appointment.status
    when "pending" then "border-dashed"
    when "cancelled" then "opacity-50 line-through"
    when "completed" then "opacity-80"
    else ""
    end
  end

  def calendar_color_for(appointment, staff_colors)
    staff_colors.fetch(appointment.staff_member_id, UNASSIGNED_COLOR)
  end

  def calendar_title(view, date)
    case view
    when "day" then date.strftime("%A, %d %B %Y")
    when "week"
      first = date.beginning_of_week(:sunday)
      last = date.end_of_week(:sunday)
      "#{first.strftime('%d %b')} – #{last.strftime('%d %b %Y')}"
    else date.strftime("%B %Y")
    end
  end

  def calendar_step(view, date, direction)
    case view
    when "day" then date + direction
    when "week" then date + (7 * direction)
    else date.beginning_of_month >> direction
    end
  end
end
