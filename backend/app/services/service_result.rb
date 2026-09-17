class ServiceResult
  attr_reader :object, :errors, :status_override

  def self.success(object = nil)
    new(success: true, object: object)
  end

  def self.failure(errors, status: :unprocessable_entity)
    new(success: false, errors: Array(errors), status: status)
  end

  def initialize(success:, object: nil, errors: [], status: nil)
    @success = success
    @object = object
    @errors = errors
    @status_override = status
  end

  def success?
    @success
  end

  def failure?
    !success?
  end

  def status
    status_override || (success? ? :ok : :unprocessable_entity)
  end
end