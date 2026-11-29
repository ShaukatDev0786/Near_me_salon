# Central booking rules. Change a number here and the whole booking flow
# (slot generation, validation, calendars) follows.
module Booking
  # A new slot starts every N minutes, counted from the staff member's opening time.
  SLOT_INTERVAL_MINUTES = 30

  # Free gap kept between two appointments of the same staff member.
  BUFFER_MINUTES = 10

  # How many days ahead a customer may book (including today).
  BOOKING_WINDOW_DAYS = 30

  # Appointment statuses that occupy a staff member's time.
  # Cancelled appointments release the slot; completed ones are history.
  BLOCKING_STATUSES = %w[pending confirmed].freeze
end
