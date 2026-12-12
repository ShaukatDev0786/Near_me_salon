class DiscoverSalonsController < ApplicationController
  # Spelling variants so "color" also finds "Colour" services.
  SERVICE_ALIASES = {
    "color" => %w[color colour],
    "colour" => %w[color colour]
  }.freeze

  helper_method :matching_services, :preselected_service?

  # Customers can discover approved salons without logging in.
  #   /search?city=Lucknow&pincode=226001&service=haircut
  def index
    @salons = Salon.approved.includes(:services).order(:name)

    city = params[:city].to_s.strip
    if city.present?
      @salons = @salons.where("city ILIKE ?", "%#{Salon.sanitize_sql_like(city)}%")
    end

    pincode = params[:pincode].to_s.strip
    if pincode.present?
      @salons = @salons.where(pincode: pincode)
    end

    # Clicking a service on the home page: only salons that offer it.
    @service_filter = params[:service].to_s.strip.first(60)
    if @service_filter.present?
      conditions = service_terms(@service_filter).map { "services.name ILIKE ?" }.join(" OR ")
      values = service_terms(@service_filter).map { |term| "%#{Service.sanitize_sql_like(term)}%" }

      matching_salon_ids = Service.where(active: true).where(conditions, *values).select(:salon_id)
      @salons = @salons.where(id: matching_salon_ids)
    end
  end

  def show
    @salon = Salon.approved.includes(:services).find(params[:id])
    @services = @salon.services.where(active: true).order(:name)
    @service_filter = params[:service].to_s.strip.first(60)
  end

  private

  def service_terms(text)
    key = text.downcase
    SERVICE_ALIASES.fetch(key, [ key ])
  end

  # Active services of +salon+ that match the clicked service (for the result cards).
  def matching_services(salon)
    return [] if @service_filter.blank?

    terms = service_terms(@service_filter)
    salon.services.select { |service| service.active? && terms.any? { |term| service.name.downcase.include?(term) } }
  end

  # True when the service should be pre-ticked on the salon page.
  def preselected_service?(service)
    return false if @service_filter.blank?

    terms = service_terms(@service_filter)
    terms.any? { |term| service.name.downcase.include?(term) }
  end
end
