# frozen_string_literal: true

class Phlex::Rails::Railtie < ::Rails::Railtie
	config.phlex = ActiveSupport::OrderedOptions.new
	config.phlex.compile = true
	config.phlex.on_compile_failure = Phlex::Compiler::DEFAULT_FAILURE_HANDLER

	# The component a file defines and any nested in it, which Zeitwerk
	# doesn't report when they're defined in the same file. A constant naming
	# a class defined elsewhere isn't that class's file. A constant whose file
	# is still loading, as when that file is required by hand and opens its
	# namespace, is listed but not yet defined, and is reported once it loads.
	# Module's reflection is called directly, so a namespace overriding it
	# can't break autoloading.
	NAME = Module.instance_method(:name)
	CONSTANTS = Module.instance_method(:constants)
	AUTOLOAD = Module.instance_method(:autoload?)
	CONST_DEFINED = Module.instance_method(:const_defined?)
	CONST_GET = Module.instance_method(:const_get)

	def self.components_in(cpath, value, components = [])
		return components unless Module === value && NAME.bind_call(value) == cpath

		components << value if Class === value && Phlex::SGML > value

		CONSTANTS.bind_call(value, false).each do |name|
			next if AUTOLOAD.bind_call(value, name, false) || !CONST_DEFINED.bind_call(value, name, false)

			components_in("#{cpath}::#{name}", CONST_GET.bind_call(value, name, false), components)
		end

		components
	end

	rake_tasks do
		load "#{__dir__}/tasks.rake"
	end

	# After eager loading, so a production app's components are compiled
	# before the server forks. Components autoloaded later are compiled as
	# they load, and the unloaded ones are forgotten once a reload finishes.
	config.after_initialize do |app|
		unless app.config.phlex.compile
			Phlex::Compiler.disable!
			next
		end

		on_failure = app.config.phlex.on_compile_failure
		Phlex::Compiler.enable!(on_failure:)
		Phlex::Compiler.loaded_components.each { |component| Phlex::Compiler.precompile(component) }

		Rails.autoloaders.each do |loader|
			loader.on_load do |cpath, value, _abspath|
				Phlex::Rails::Railtie.components_in(cpath, value).each { |component| Phlex::Compiler.precompile(component) }
			end
		end

		# Only an app that reloads unloads classes. Registered otherwise, the
		# callback's block captures `unloaded`, which stops an app that calls
		# `Rails.application.ractorize!` (Rails 8.2) from making its callbacks
		# shareable.
		next unless app.config.reloading_enabled?

		unloaded = []

		Rails.autoloaders.each do |loader|
			loader.on_unload do |cpath, value, _abspath|
				unloaded.concat(Phlex::Rails::Railtie.components_in(cpath, value))
			end
		end

		app.reloader.after_class_unload do
			Phlex::Compiler.forget(*unloaded)
			unloaded.clear
		end
	end
end
