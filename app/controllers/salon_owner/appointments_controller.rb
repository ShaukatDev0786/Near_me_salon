class SalonOwner::AppointmentsController < ApplicationController
  before_action :authenticate_user!
  before_action :require_salon_owner!
  before_action :set_appointment, only: [ :show, :confirm, :complete, :cancel, :update_attendance, :record_payment ]

  CALENDAR_VIEWS = %w[day week month].freeze

  # Day / week / month calendar of the owner's appointments.
  #   GET /salon_owner/appointments/calendar?view=week&date=2026-12-03&salon_id=1&staff_member_id=2&status=confirmed
  def calendar
    @view = CALENDAR_VIEWS.include?(params[:view]) ? params[:view] : "week"
    @date = parse_date(params[:date]) || Time.zone.today

    @owner_salons = current_user.salons.order(:name)
    @selected_salon = @owner_salons.find_by(id: params[:salon_id])

    staff_scope = StaffMember.where(salon_id: (@selected_salon ? @selected_salon.id : @owner_salons.select(:id)))
    @staff_options = staff_scope.includes(:salon).order(:name)
    @selected_staff = @staff_options.find_by(id: params[:staff_member_id])

    @staff_colors = @staff_options.each_with_index.to_h do |staff, index|
      [ staff.id, CalendarHelper::STAFF_COLORS[index % CalendarHelper::STAFF_COLORS.size] ]
    end

    @range_start, @range_end = calendar_range(@view, @date)

    appointments = Appointment
      .joins(:salon)
      .where(salons: { user_id: current_user.id })
      .where(appointment_at: @range_start.beginning_of_day..@range_end.end_of_day)
      .includes(:user, :staff_member, :service, :salon, appointment_services: :service)
      .order(:appointment_at)

    appointments = appointments.where(salon_id: @selected_salon.id) if @selected_salon
    appointments = appointments.where(staff_member_id: @selected_staff.id) if @selected_staff

    @status = params[:status].to_s
    appointments =
      case @status
      when "all" then appointments
      when *Appointment::STATUSES then appointments.where(status: @status)
      else
        @status = ""
        appointments.where.not(status: "cancelled") # default: hide cancelled
      end

    @appointments = appointments.to_a
    @appointments_by_date = @appointments.group_by { |appointment| appointment.appointment_at.to_date }
  end

  def index
    @appointments = Appointment
      .joins(:salon)
      .where(salons: { user_id: current_user.id })
      .includes(:salon, :service, :user, :staff_member, appointment_services: :service)
      .order(appointment_at: :desc)

    # Salons available to the logged-in owner.
    @owner_salons = current_user.salons.order(:name)

    # Filter appointments by a selected salon.
    if params[:salon_id].present?
      @selected_salon = @owner_salons.find(params[:salon_id])

      @appointments = @appointments.where(
        salons: { id: @selected_salon.id }
      )
    end
    # Search by customer email, salon name, or service name.
    if params[:q].present?
      search_term = "%#{Appointment.sanitize_sql_like(params[:q].strip)}%"

      @appointments = @appointments
        .joins(:user, :service)
        .where(
          "users.email ILIKE :term OR salons.name ILIKE :term OR services.name ILIKE :term",
          term: search_term
        )
    end

    # Filter by appointment status.
    if Appointment::STATUSES.include?(params[:status])
      @appointments = @appointments.where(status: params[:status])
    end

    # Filter by attendance status.
    if Appointment::ATTENDANCE_STATUSES.include?(params[:attendance_status])
      @appointments = @appointments.where(attendance_status: params[:attendance_status])
    end

    # Filter by payment status.
    if Appointment::PAYMENT_STATUSES.include?(params[:payment_status])
      @appointments = @appointments.where(payment_status: params[:payment_status])
    end

    # Filter by approval status.
    if Appointment::APPROVAL_STATUSES.include?(params[:approval_status])
      @appointments = @appointments.where(approval_status: params[:approval_status])
    end

    # Filter by date range.
    if params[:date_from].present?
      begin
        start_date = Date.iso8601(params[:date_from]).beginning_of_day
        @appointments = @appointments.where("appointment_at >= ?", start_date)
      rescue Date::Error
        flash.now[:alert] = "Invalid start date. Please select a valid date."
      end
    end

    if params[:date_to].present?
      begin
        end_date = Date.iso8601(params[:date_to]).end_of_day
        @appointments = @appointments.where("appointment_at <= ?", end_date)
      rescue Date::Error
        flash.now[:alert] = "Invalid end date. Please select a valid date."
      end
    end

    @appointments = @appointments.page(params[:page]).per(10)

    # Dashboard counts across all appointments belonging to this owner.
    owner_appointments = Appointment
      .joins(:salon)
      .where(salons: { user_id: current_user.id })

    @total_appointments = owner_appointments.count
    @pending_appointments = owner_appointments.where(status: "pending").count
    @today_appointments = owner_appointments.where(appointment_at: Time.zone.today.all_day).count
    @unpaid_appointments = owner_appointments.where(payment_status: "unpaid").count
  end

  def show
  end

  def confirm
    unless @appointment.status == "pending"
      redirect_to salon_owner_appointment_path(@appointment), alert: "Only pending appointments can be confirmed."
      return
    end

    if @appointment.update!(status: "confirmed")
      AppointmentMailer.appointment_approved(@appointment).deliver_later

      reminder_time = @appointment.appointment_at - 30.minutes

      if reminder_time > Time.current
        AppointmentReminderJob.set(wait_until: reminder_time).perform_later(@appointment.id)
      end
    end

    staff_reminder_time = @appointment.appointment_at - 5.minutes

    if @appointment.staff_member_id.present? && staff_reminder_time > Time.current

      StaffAppointmentReminderJob.set(wait_until: staff_reminder_time).perform_later(@appointment.id, @appointment.staff_member_id)
    end

    redirect_to salon_owner_appointment_path(@appointment), notice: "Appointment confirmed successfully."
  end

  def cancel
    unless %w[pending confirmed].include?(@appointment.status)
      redirect_to salon_owner_appointment_path(@appointment), alert: "This appointment cannot be cancelled."
      return
    end

    @appointment.update!(status: "cancelled")
    AppointmentMailer.appointment_cancelled(@appointment).deliver_later
    redirect_to salon_owner_appointment_path(@appointment), notice: "Appointment cancelled successfully."
  end

  def update_attendance
    attendance = params[:attendance_status]

    unless Appointment::ATTENDANCE_STATUSES.include?(attendance) && %w[attended no_show].include?(attendance)
      redirect_to salon_owner_appointment_path(@appointment),
                  alert: "Please select a valid attendance status."
      return
    end

    unless %w[confirmed completed].include?(@appointment.status)
      redirect_to salon_owner_appointment_path(@appointment),
                  alert: "Only confirmed or completed appointments can have attendance recorded."
      return
    end

    if @appointment.update(attendance_status: attendance)
      redirect_to salon_owner_appointment_path(@appointment),
                  notice: "Attendance updated successfully."
    else
      redirect_to salon_owner_appointment_path(@appointment),
                  alert: @appointment.errors.full_messages.to_sentence
    end
  end

  def record_payment
    payment_status = params[:payment_status]
    payment_method = params[:payment_method].to_s.strip.presence

    unless %w[unpaid paid refunded].include?(payment_status)
      redirect_to salon_owner_appointment_path(@appointment),
                  alert: "Please select a valid payment status."
      return
    end

    if payment_status == "paid" && payment_method.blank?
      redirect_to salon_owner_appointment_path(@appointment),
                  alert: "Please select a payment method."
      return
    end

    attributes = {
      payment_status: payment_status,
      payment_method: payment_status == "paid" ? payment_method : nil,
      paid_at: payment_status == "paid" ? (@appointment.paid_at || Time.current) : nil
    }

    if @appointment.update(attributes)
      redirect_to salon_owner_appointment_path(@appointment),
                  notice: "Payment details updated successfully."
    else
      redirect_to salon_owner_appointment_path(@appointment),
                  alert: @appointment.errors.full_messages.to_sentence
    end
  end

  def complete
    @appointment = Appointment.joins(:salon).where(salons: { user_id: current_user.id }).find(params[:id])

    unless @appointment.status == "confirmed" && @appointment.approval_status == "approved"
      redirect_to salon_owner_appointment_path(@appointment), alert: "Only confirmed and approved appointments can be completed."
      return
    end

    unless @appointment.attendance_status == "attended"
      redirect_to salon_owner_appointment_path(@appointment), alert: "Please mark the customer as Attended before completing the appointment."
      return
    end

    unless @appointment.payment_status == "paid"
      redirect_to salon_owner_appointment_path(@appointment), alert: "Please complete the payment before completing the appointment."
      return
    end

    if @appointment.update(status: "completed")
      redirect_to salon_owner_appointment_path(@appointment), notice: "Appointment completed successfully."
    else
      redirect_to salon_owner_appointment_path(@appointment), alert: @appointment.errors.full_messages.to_sentence
    end
  end

  private

  def set_appointment
    @appointment = Appointment
      .joins(:salon)
      .where(salons: { user_id: current_user.id })
      .find(params[:id])
  end

  def parse_date(value)
    Date.iso8601(value.to_s)
  rescue Date::Error
    nil
  end

  # Week starts on Sunday; the month range is padded to whole weeks so the
  # month grid can show leading/trailing days.
  def calendar_range(view, date)
    case view
    when "day" then [ date, date ]
    when "week" then [ date.beginning_of_week(:sunday), date.end_of_week(:sunday) ]
    else [ date.beginning_of_month.beginning_of_week(:sunday), date.end_of_month.end_of_week(:sunday) ]
    end
  end
end
