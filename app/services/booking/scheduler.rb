module Booking
  # Creates an appointment safely.
  #
  # Availability shown on screen can be stale, so everything is checked again
  # here inside a transaction while the candidate staff rows are locked
  # (SELECT ... FOR UPDATE). Two customers booking the same staff member at
  # the same moment are therefore serialised: the second one gets a clear
  # "no longer available" error instead of a double booking.
  class Scheduler
    Result = Struct.new(:appointment, :error, keyword_init: true) do
      def success?
        error.nil?
      end
    end

    def initialize(user:, salon:, services:, start_time:, staff_member_id: nil, notes: nil)
      @user            = user
      @salon           = salon
      @services        = services.to_a
      @start_time      = start_time
      @staff_member_id = staff_member_id.presence
      @notes           = notes
    end

    def call
      return failure("Please select at least one service.") if @services.empty?
      return failure("Please choose a date and time.") if @start_time.blank?

      start_time = @start_time.in_time_zone
      duration   = @services.sum { |service| service.duration.to_i }

      return failure("The appointment time must be in the future.") if start_time <= Time.current
      return failure("Appointments can only be booked up to #{Booking::BOOKING_WINDOW_DAYS} days ahead.") if
        start_time.to_date > Time.zone.today + (Booking::BOOKING_WINDOW_DAYS - 1)

      appointment = nil
      error = nil

      Appointment.transaction do
        staff_list = locked_staff
        if @staff_member_id && staff_list.empty?
          error = "The selected staff member is not available."
          next
        end

        free = staff_list.select { |staff| staff.bookable_at?(start_time, duration) }
        chosen = pick_staff(free, start_time)

        if chosen.nil?
          error = "Sorry, that time was just taken or is no longer available. Please choose another time."
          next
        end

        appointment = build_appointment(chosen, start_time)
        appointment.save!
      end

      error ? failure(error) : Result.new(appointment: appointment)
    rescue ActiveRecord::RecordInvalid => e
      failure(e.record.errors.full_messages.to_sentence)
    end

    private

    def failure(message)
      Result.new(error: message)
    end

    # Lock in a stable order (by id) so concurrent bookings cannot deadlock.
    def locked_staff
      scope = @salon.staff_members.where(active: true)
      scope = scope.where(id: @staff_member_id) if @staff_member_id
      scope.order(:id).lock.to_a
    end

    # "Any available staff": the free staff member with the fewest bookings that day.
    def pick_staff(free, start_time)
      return free.first if free.size <= 1

      counts = Appointment.blocking
                          .where(staff_member_id: free.map(&:id), appointment_at: start_time.all_day)
                          .group(:staff_member_id).count

      free.min_by { |staff| [ counts.fetch(staff.id, 0), staff.id ] }
    end

    def build_appointment(staff, start_time)
      appointment = @user.appointments.build(
        salon: @salon,
        service: @services.first,
        staff_member: staff,
        appointment_at: start_time,
        status: "pending",
        notes: @notes
      )

      @services.each do |service|
        appointment.appointment_services.build(
          service: service, price: service.price, duration: service.duration
        )
      end

      appointment
    end
  end
end