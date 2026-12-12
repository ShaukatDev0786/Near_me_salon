class SalonOwner::SalonsController < SalonOwner::BaseController

  def destroy
    salon = current_user.salons.find(params[:id])
    salon.destroy!

    redirect_to salon_owner_dashboard_path, notice: "#{salon.name} was deleted.", status: :see_other
  end
end
