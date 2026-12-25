class Users::PasswordsController < Devise::PasswordsController
  protected

  def after_resetting_password_path_for(resource)
    root_path
  end

  def resource_params
    params.expect(resource_name => [:username, :email, :reset_password_token, :password, :password_confirmation])
  end
end
