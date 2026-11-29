class AddEndsAtToAppointments < ActiveRecord::Migration[8.1]
  def up
    add_column :appointments, :ends_at, :datetime

    # Back-fill existing appointments: start + sum of booked service durations,
    # falling back to the single service duration, then to 30 minutes.
    execute <<~SQL.squish
      UPDATE appointments
      SET ends_at = appointment_at + INTERVAL '1 minute' * COALESCE(
        (SELECT SUM(appointment_services.duration)
           FROM appointment_services
          WHERE appointment_services.appointment_id = appointments.id),
        (SELECT services.duration
           FROM services
          WHERE services.id = appointments.service_id),
        30
      )
    SQL

    change_column_null :appointments, :ends_at, false

    # Fast overlap lookups per staff member.
    add_index :appointments, [ :staff_member_id, :appointment_at, :ends_at ],
              name: "index_appointments_on_staff_and_time_range"
  end

  def down
    remove_index :appointments, name: "index_appointments_on_staff_and_time_range"
    remove_column :appointments, :ends_at
  end
end
