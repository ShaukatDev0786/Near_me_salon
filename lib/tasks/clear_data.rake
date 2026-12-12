# Deletes app data for testing. Never runs in production.
#   bin/rails data:clear CONFIRM=yes
#   bin/rails data:clear CONFIRM=yes KEEP_ADMIN=yes
namespace :data do
  desc "Delete all salons, appointments, staff, services, reviews and users (development/test only)"
  task clear: :environment do
    abort "Stopped: this task only runs in development or test." unless Rails.env.local?
    abort "Nothing deleted. Run again with CONFIRM=yes" unless ENV["CONFIRM"] == "yes"

    users = ENV["KEEP_ADMIN"] == "yes" ? User.where.not(role: "admin") : User.all

    ActiveRecord::Base.transaction do
      # Children first, so foreign keys are never broken.
      [ Review, AppointmentService, Appointment, StaffWorkingHour, StaffMember, Service, Salon ].each do |model|
        puts "#{model.name}: #{model.delete_all} deleted"
      end
      puts "User: #{users.delete_all} deleted"
    end
  end
end


# delete everything, including all users
# bin/rails data:clear CONFIRM=yes

# delete everything but keep admin accounts
# bin/rails data:clear CONFIRM=yes KEEP_ADMIN=yes
