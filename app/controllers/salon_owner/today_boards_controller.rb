module SalonOwner
  class TodayBoardsController < SalonOwner::BaseController
    before_action :set_salons

    # GET /salon_owner/today_board            all my salons
    # GET /salon_owner/today_board?salon_id=1 one salon
    def show
      @board = TodayBoard.new(@salon || @salons.to_a)
      # The page re-requests itself to refresh; send only the board part then.
      render partial: "board", locals: { board: @board } if params[:fragment]
    end

    # PATCH /salon_owner/today_board/complete
    def complete
      appointment = Appointment.where(salon_id: @salons.map(&:id)).find(params[:appointment_id])

      allowed = appointment.status == "confirmed" &&
                appointment.approval_status == "approved" &&
                TodayBoard.completion_blockers(appointment).empty?

      if allowed && appointment.update(status: "completed")
        flash[:notice] = "Appointment completed."
      else
        flash[:alert] = "Mark attendance and payment before completing."
      end

      redirect_to salon_owner_today_board_path(salon_id: @salon&.id), status: :see_other
    end

    private

    # Owners can only ever open their own salons.
    def set_salons
      @salons = current_user.salons.order(:name)
      @salon = @salons.find(params[:salon_id]) if params[:salon_id].present?
      redirect_to root_path, alert: "Add a salon first." if @salons.empty?
    end
  end
end
