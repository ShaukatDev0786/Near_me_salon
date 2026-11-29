class AppointmentsController < ApplicationController
  # Only logged-in customers can book appointments.
  before_action :authenticate_user!
  before_action :require_customer!

  before_action :set_salon, only: [ :new, :create ]
  before_action :ensure_salon_approved!, only: [ :new, :create ]
  before_action :set_appointment, only: [ :show, :cancel ]

  # Show the current customer's appointments.
  def index
    @appointments = current_user.appointments
      .includes(:salon, :service, :staff_member)
      .order(appointment_at: :desc)
  end

  # Booking page: pick date, time slot and staff for the chosen services.
  def new
    @appointment = current_user.appointments.build
    load_services
  end

  # Save a new appointment. All availability rules are re-checked on the
  # server inside Booking::Scheduler (transaction + row locks).
  def create
    load_services
    @appointment = current_user.appointments.build(notes: appointment_params[:notes])

    unless @selected_ids.any? && @selected_services.size == @selected_ids.size
      @appointment.errors.add(:service, "selection is invalid or unavailable")
      render :new, status: :unprocessable_entity
      return
    end

    result = Booking::Scheduler.new(
      user: current_user,
      salon: @salon,
      services: @selected_services,
      start_time: parse_start_time,
      staff_member_id: params[:staff_member_id],
      notes: appointment_params[:notes]
    ).call

    if result.success?
      AppointmentMailer.booking_confirmation(result.appointment).deliver_later
      redirect_to appointments_path, notice: "Appointment booked successfully."
    else
      @appointment.errors.add(:base, result.error)
      render :new, status: :unprocessable_entity
    end
  end

  # Display one of the current customer's appointments.
  def show
  end

  # Allow customers to cancel their own pending appointments.
  def cancel
    unless @appointment.status == "pending"
      redirect_to appointments_path,
        alert: "Only pending appointments can be cancelled."
      return
    end

    @appointment.update!(status: "cancelled")

    redirect_to appointments_path, notice: "Appointment cancelled successfully."
  end

  private

  def require_customer!
    return if current_user.customer?

    redirect_to root_path, alert: "Only customers can book appointments."
  end

  def set_salon
    @salon = Salon.find(params[:salon_id])
  end

  # Prevent booking at salons that are not approved by an admin.
  def ensure_salon_approved!
    return if @salon.approval_status == "approved"

    redirect_to root_path,
      alert: "This salon is not currently available for appointments."
  end

  def set_appointment
    @appointment = current_user.appointments.find(params[:id])
  end

  def load_services
    @services = @salon.services.where(active: true).order(:name)

    @selected_ids = Array(params[:service_ids]).reject(&:blank?).map(&:to_s).uniq
    @selected_ids = [ params[:service_id].to_s ] if @selected_ids.empty? && params[:service_id].present?

    @selected_services = @services.where(id: @selected_ids).to_a
    @total_duration = @selected_services.sum { |service| service.duration.to_i }
    @total_price = @selected_services.sum { |service| service.price.to_d }
  end

  def parse_start_time
    value = params.dig(:appointment, :appointment_at).to_s
    value.present? ? Time.zone.parse(value) : nil
  rescue ArgumentError
    nil
  end

  def appointment_params
    params.fetch(:appointment, {}).permit(:notes)
  end
end
