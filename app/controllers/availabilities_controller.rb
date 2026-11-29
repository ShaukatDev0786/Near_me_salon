# JSON endpoint used by the customer booking calendar.
#
#   GET /salons/:salon_id/availability?service_ids[]=1&service_ids[]=2&month=2026-12
#       -> status of every day in that month
#   GET /salons/:salon_id/availability?service_ids[]=1&date=2026-12-03
#       -> bookable start times (and free staff) for that date
class AvailabilitiesController < ApplicationController
  before_action :authenticate_user!
  before_action :require_customer!
  before_action :set_salon
  before_action :set_services

  def show
    availability = Booking::Availability.new(salon: @salon, duration: @services.sum { |s| s.duration.to_i })

    if params[:date].present?
      date = parse_date(params[:date])
      return render_bad_request("Invalid date.") unless date

      render json: availability.day_payload(date)
    else
      month = parse_month(params[:month]) || availability.today.beginning_of_month
      render json: availability.month_payload(month)
    end
  end

  private

  def require_customer!
    return if current_user.customer?

    render json: { error: "Only customers can book appointments." }, status: :forbidden
  end

  def set_salon
    @salon = Salon.approved.find(params[:salon_id])
  end

  def set_services
    ids = Array(params[:service_ids]).reject(&:blank?).map(&:to_i).uniq
    @services = @salon.services.where(active: true, id: ids).to_a

    return if ids.any? && @services.size == ids.size

    render_bad_request("Please select valid services.")
  end

  def parse_date(value)
    Date.iso8601(value.to_s)
  rescue Date::Error
    nil
  end

  def parse_month(value)
    Date.strptime("#{value}-01", "%Y-%m-%d")
  rescue Date::Error
    nil
  end

  def render_bad_request(message)
    render json: { error: message }, status: :bad_request
  end
end
