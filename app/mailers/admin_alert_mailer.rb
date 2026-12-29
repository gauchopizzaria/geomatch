# E-mail de AdminSecurityAlert para o dono da Central
class AdminAlertMailer < ApplicationMailer
  def alert(owner_id, title, lines)
    @owner = User.find_by(id: owner_id)
    return unless @owner

    @title = title
    @lines = Array(lines)
    mail(to: @owner.email, subject: "#{title} — GeoMatch Central")
  end
end
