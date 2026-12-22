# frozen_string_literal: true

require "json"
require "open3"
require "tmpdir"

# Each test boots a Rails app of its own in a subprocess, since compiling,
# eager loading and reloading change global state.
class CompilerTest < Quickdraw::Test
	CARD = <<~RUBY
		# frozen_string_literal: true

		class Card < Phlex::HTML
			def view_template = div { "card" }
		end
	RUBY

	def with_app(env: "production", config: "", files: { "app/components/card.rb" => CARD })
		Dir.mktmpdir do |root|
			{
				"config/application.rb" => <<~RUBY,
					# frozen_string_literal: true

					require "rails"
					require "action_controller/railtie"
					require "phlex/rails"
					require "json"

					FAILURES = []

					def compiled_method?(component, name)
						Phlex.__compiled_source_maps__.key?(component.instance_method(name).source_location[0])
					end

					class App < Rails::Application
						config.root = #{root.inspect}
						config.eager_load = #{env == 'production'}
						config.enable_reloading = #{env == 'development'}
						config.logger = Logger.new(nil)
						config.secret_key_base = "secret"
						#{config}
					end
				RUBY
				"config/environment.rb" => <<~RUBY,
					# frozen_string_literal: true

					require_relative "application"

					App.initialize!
				RUBY
				"Rakefile" => <<~RUBY,
					# frozen_string_literal: true

					require_relative "config/application"

					Rails.application.load_tasks
				RUBY
				**files,
			}.each do |path, source|
				path = File.join(root, path)
				FileUtils.mkdir_p(File.dirname(path))
				File.write(path, source)
			end

			yield root
		end
	end

	def run_in(root, *command)
		output, error, status = Open3.capture3({ "RAILS_ENV" => nil }, RbConfig.ruby, "-rbundler/setup", *command, chdir: root)
		assert(status.success?) { error }
		output
	end

	def boot(root, script)
		File.write(File.join(root, "script.rb"), <<~RUBY)
			# frozen_string_literal: true

			require_relative "config/environment"

			result = begin
				#{script}
			end

			puts JSON.dump(result)
		RUBY

		(line = run_in(root, "script.rb").lines.last) && JSON.parse(line)
	end

	test "components are compiled by default once a production app boots" do
		with_app do |root|
			assert_equal boot(root, <<~RUBY), [true, true, true, "<div>card</div>"]
				[
					App.config.phlex.compile,
					Phlex::Compiler.enabled?,
					compiled_method?(Card, :view_template),
					Card.new.call,
				]
			RUBY
		end
	end

	# Its block would capture the components to forget, and Rails 8.2's
	# `Rails.application.ractorize!` makes every callback Ractor-shareable.
	test "a production app registers no callback for reloads, which it never does" do
		with_app do |root|
			assert_equal boot(root, <<~RUBY), []
				App.reloader.__callbacks[:class_unload]
					.map(&:filter).grep(Proc)
					.map { |callback| callback.source_location[0] }
					.grep(%r{/phlex/rails/})
			RUBY
		end
	end

	test "a component that says compile false isn't compiled at boot" do
		files = {
			"app/components/legacy.rb" => <<~RUBY,
				# frozen_string_literal: true

				class Legacy < Phlex::HTML
					compile false

					def view_template = div { "legacy" }
				end
			RUBY
		}

		with_app(files:) do |root|
			assert_equal boot(root, "[compiled_method?(Legacy, :view_template), Legacy.call]"), [false, "<div>legacy</div>"]
		end
	end

	test "components are compiled as soon as they're autoloaded in development" do
		with_app(env: "development") do |root|
			assert_equal boot(root, <<~RUBY), [true, true]
				[
					!Object.autoload?(:Card).nil?,
					compiled_method?(Card, :view_template),
				]
			RUBY
		end
	end

	test "components nested in an autoloaded file are compiled and forgotten with it" do
		files = {
			"app/components/card.rb" => <<~RUBY,
				# frozen_string_literal: true

				class Card < Phlex::HTML
					class Header < Phlex::HTML
						def view_template = h1 { "header" }
					end

					def view_template = div { "card" }
				end
			RUBY
		}

		with_app(env: "development", files:) do |root|
			assert_equal boot(root, <<~RUBY), [true, false]
				header = Card::Header
				compiled = compiled_method?(header, :view_template)
				path = header.instance_method(:view_template).source_location[0]

				Rails.application.reloader.reload!

				[compiled, Phlex.__compiled_source_maps__.key?(path)]
			RUBY
		end
	end

	test "reloading compiles the new class and forgets the old one" do
		with_app(env: "development") do |root|
			assert_equal boot(root, <<~RUBY), [true, false, true, "<div>card</div>"]
				old = Card
				old_path = old.instance_method(:view_template).source_location[0]
				was_mapped = Phlex.__compiled_source_maps__.key?(old_path)

				Rails.application.reloader.reload!

				[
					was_mapped,
					Phlex.__compiled_source_maps__.key?(old_path),
					!Card.equal?(old) && compiled_method?(Card, :view_template),
					Card.new.call,
				]
			RUBY
		end
	end

	test "phlex-rails doesn't override what the compiler inlines through" do
		with_app do |root|
			assert_equal boot(root, <<~RUBY), [true, true]
				environment = Phlex::Compiler::Environment.new(Card)

				[environment.helper?(:render), !environment.svg_environment.nil?]
			RUBY
		end
	end

	test "a compiled kit call renders the reloaded component" do
		files = {
			"config/initializers/phlex.rb" => <<~RUBY,
				# frozen_string_literal: true

				module Components
					extend Phlex::Kit
				end

				Rails.autoloaders.main.push_dir("\#{Rails.root}/app/kit", namespace: Components)
			RUBY
			"app/kit/page.rb" => <<~RUBY,
				# frozen_string_literal: true

				class Components::Page < Phlex::HTML
					include Components

					def view_template = main { Badge("new") { "!" } }
				end
			RUBY
			"app/kit/badge.rb" => <<~RUBY,
				# frozen_string_literal: true

				class Components::Badge < Phlex::HTML
					def initialize(text) = @text = text

					def view_template(&) = span { plain @text; yield }
				end
			RUBY
		}

		with_app(env: "development", files:) do |root|
			assert_equal boot(root, <<~RUBY), [true, "<main><span>new!</span></main>", "<main><b>new!</b></main>", "<main><b>new!</b></main>"]
				page = Components::Page
				before = page.new.call
				compiled = compiled_method?(page, :view_template)

				path = Rails.root.join("app/kit/badge.rb")
				path.write(path.read.sub("span", "b"))
				Rails.application.reloader.reload!

				# The unloaded page's compiled call reads the constant again too.
				[compiled, before, Components::Page.new.call, page.new.call]
			RUBY
		end
	end

	test "reloading leaves the unloaded components to autoload when they're next used" do
		files = {
			"app/components/card.rb" => CARD,
			"app/components/badge.rb" => <<~RUBY,
				# frozen_string_literal: true

				class Badge < Phlex::HTML
					def view_template = span { "badge" }
				end
			RUBY
		}

		with_app(env: "development", files:) do |root|
			assert_equal boot(root, <<~RUBY), [true, true, "<span>badge</span>"]
				Card.new.call
				Badge.new.call

				Rails.application.reloader.reload!

				[
					!Object.autoload?(:Card).nil?,
					!Object.autoload?(:Badge).nil?,
					Badge.new.call,
				]
			RUBY
		end
	end

	test "reloading a file that names a component defined elsewhere leaves that component alone" do
		files = {
			"app/components/card.rb" => CARD,
			"app/components/aliased_card.rb" => <<~RUBY,
				# frozen_string_literal: true

				AliasedCard = Phlex::HTML
			RUBY
		}

		with_app(env: "development", files:) do |root|
			assert_equal boot(root, <<~RUBY), ["Phlex::HTML", "<div>card</div>"]
				AliasedCard
				Card.new.call

				Rails.application.reloader.reload!

				[AliasedCard.name, Card.new.call]
			RUBY
		end
	end

	test "requiring a component's file by hand before its namespace loads compiles it" do
		files = {
			"app/components/reports.rb" => <<~RUBY,
				# frozen_string_literal: true

				module Reports
				end
			RUBY
			"app/components/reports/summary.rb" => <<~RUBY,
				# frozen_string_literal: true

				class Reports::Summary < Phlex::HTML
					def view_template = p { "summary" }
				end
			RUBY
			"app/components/reports/exporter.rb" => <<~RUBY,
				# frozen_string_literal: true

				module Reports
					class Exporter < Phlex::HTML
						class Row < Phlex::HTML
							def view_template = td { "row" }
						end

						def view_template = div { "exporter" }
					end
				end
			RUBY
		}

		with_app(env: "development", files:) do |root|
			assert_equal boot(root, <<~RUBY), [true, true, true, "<p>summary</p>"]
				require Rails.root.join("app/components/reports/exporter").to_s

				[
					compiled_method?(Reports::Exporter, :view_template),
					compiled_method?(Reports::Exporter::Row, :view_template),
					compiled_method?(Reports::Summary, :view_template),
					Reports::Summary.new.call,
				]
			RUBY
		end
	end

	test "setting config.phlex.compile to false leaves components uncompiled" do
		with_app(config: "config.phlex.compile = false") do |root|
			assert_equal boot(root, <<~RUBY), [false, false, "<div>card</div>"]
				[
					Phlex::Compiler.enabled?,
					compiled_method?(Card, :view_template),
					Card.new.call,
				]
			RUBY
		end
	end

	test "a component that can't be compiled is reported to the failure handler and renders uncompiled" do
		files = {
			"app/components/delegating.rb" => <<~RUBY,
				# frozen_string_literal: true

				class Delegating < Phlex::HTML
					def view_template = delegate("delegated")

					ruby2_keywords def delegate(*args) = div { plain(*args) }
				end
			RUBY
		}

		with_app(files:, config: "config.phlex.on_compile_failure = -> (component, error) { FAILURES << [component.name, error.class.name] }") do |root|
			assert_equal boot(root, "[FAILURES, Delegating.new.call]"), [[["Delegating", "Phlex::Compiler::Error"]], "<div>delegated</div>"]
		end
	end

	test "phlex:compiler:explain lists what each component leaves to the runtime" do
		files = {
			"app/components/card.rb" => CARD,
			"app/components/legacy.rb" => <<~RUBY,
				# frozen_string_literal: true

				class Legacy < Phlex::HTML
					compile false

					def view_template = div(**{}) { "legacy" }
				end
			RUBY
			"app/components/splatted.rb" => <<~RUBY,
				# frozen_string_literal: true

				class Splatted < Phlex::HTML
					def initialize(**attributes) = @attributes = attributes

					def view_template = div(**@attributes) { "splatted" }
				end
			RUBY
		}

		with_app(files:) do |root|
			assert_equal run_in(root, "-e", "require 'rake'; Rake.application.run(ARGV)", "phlex:compiler:explain"), <<~TEXT
				app/components/legacy.rb:3: Legacy says compile false, so it and its subclasses render uncompiled
				app/components/splatted.rb:6: div's attributes are serialised together because a key is splatted or isn't a literal
			TEXT
		end
	end

	test "phlex:compiler:explain says when everything compiles" do
		with_app do |root|
			assert_equal run_in(root, "-e", "require 'rake'; Rake.application.run(ARGV)", "phlex:compiler:explain"), <<~TEXT
				Every component compiles in full.
			TEXT
		end
	end

	test "phlex:compiler:source shows the Ruby a component compiles to" do
		with_app do |root|
			output = run_in(root, "-e", "require 'rake'; Rake.application.run(ARGV)", "phlex:compiler:source[Card]")

			assert output.start_with?("# -*- coding: UTF-8; frozen_string_literal: true -*-\n# app/components/card.rb\nclass Card\n")
			assert output.include?("<div>card</div>")
		end
	end

	test "phlex:compiler:source says when a component has nothing to compile" do
		files = {
			"app/components/plain.rb" => <<~RUBY,
				# frozen_string_literal: true

				class Plain < Phlex::HTML
					def label = "plain Ruby"
				end
			RUBY
		}

		with_app(files:) do |root|
			assert_equal run_in(root, "-e", "require 'rake'; Rake.application.run(ARGV)", "phlex:compiler:source[Plain]"), "Plain has nothing to compile.\n"
		end
	end
end
