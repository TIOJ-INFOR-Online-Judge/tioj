# encoding: utf-8

class AttachmentUploader < CarrierWave::Uploader::Base

  # Include RMagick or MiniMagick support:
  # include CarrierWave::RMagick
  # include CarrierWave::MiniMagick

  # Choose what kind of storage to use for this uploader:
  storage :file
  # storage :fog

  # Override the directory where uploaded files will be stored.
  # This is a sensible default for uploaders that are meant to be mounted:
  def store_dir
    "uploads/#{model.class.to_s.underscore}/#{model.article_id}/#{model.id}"
  end

  def move_to_cache
    true
  end

  def move_to_store
    true
  end

  # Provide a default URL as a default if there hasn't been a file uploaded:
  # def default_url
  #   # For Rails 3.1+ asset pipeline compatibility:
  #   # ActionController::Base.helpers.asset_path("fallback/" + [version_name, "default.png"].compact.join('_'))
  #
  #   "/images/fallback/" + [version_name, "default.png"].compact.join('_')
  # end

  # Process files as they are uploaded:
  # process scale: [200, 300]
  #
  # def scale(width, height)
  #   # do something
  # end

  # Create different versions of your uploaded files:
  # version :thumb do
  #   process resize_to_fit: [50, 50]
  # end

  # Add a white list of extensions which are allowed to be uploaded.
  # For images you might use something like this:
  # def extension_white_list
  #   %w(jpg jpeg gif png)
  # end

  MAX_NAME_BYTES = 255 - "-#{SecureRandom.uuid}".bytesize

  def filename
    return unless super
    name = shorten(super)
    ext = File.extname(name)
    "#{File.basename(name, ext)}-#{@uuid ||= SecureRandom.uuid}#{ext}"
  end

  private

  # also used as the name of the cached file
  def original_filename=(name)
    super(shorten(name))
  end

  def shorten(name)
    ext = File.extname(name)
    ext = '' if ext.bytesize >= MAX_NAME_BYTES
    File.basename(name, ext).truncate_bytes(MAX_NAME_BYTES - ext.bytesize, omission: '') + ext
  end

end
