class ProjectsController < ApplicationController
  def index
    @projects = Project.listed.order(:user, :project_name)

    SyncProjectsJob.perform_later if @projects.empty?
  end

  def show
    @project = Project.find_journal(params[:user], params[:project_name])
    render_not_found unless @project.present?
  end

  def new
  end

  private

  def render_not_found
    render file: "#{Rails.root}/public/404.html", status: :not_found
  end
end
