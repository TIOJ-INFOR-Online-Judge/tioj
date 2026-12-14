# Be sure to restart your server when you modify this file.

# Version of your assets, change this if you want to expire all your assets.
Rails.application.config.assets.version = "1.0"

# Add additional assets to the asset load path.
Rails.application.config.assets.paths << 'node_modules'
Rails.application.config.assets.paths << 'node_modules/bootstrap-icons/font'

# Precompile additional assets.
# application.js, application.css, and all non-JS/CSS in the app/assets
# folder are already added.

# Rails.application.config.assets.precompile += %w( submissions.js )

# Bootstrap 5 is customized by @import-ing its sources after variable overrides, which
# Sass has no @use equivalent for; dependency warnings come from Bootstrap / ActiveAdmin themselves.
Rails.application.config.sass.quiet_deps = true
Rails.application.config.sass.silence_deprecations = %w[import]
