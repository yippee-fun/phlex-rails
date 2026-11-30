# frozen_string_literal: true

class TurboRefreshesWithTest < Quickdraw::Test
	# Mirrors Turbo::DriveHelper, which turbo-rails provides.
	module TurboDriveHelper
		def turbo_refreshes_with(method: :replace, scroll: :reset)
			provide :head, turbo_refresh_method_tag(method)
			provide :head, turbo_refresh_scroll_tag(scroll)
		end

		def turbo_refresh_method_tag(method = :replace)
			tag.meta(name: "turbo-refresh-method", content: method)
		end

		def turbo_refresh_scroll_tag(scroll = :reset)
			tag.meta(name: "turbo-refresh-scroll", content: scroll)
		end
	end

	class YieldingLayout < Phlex::HTML
		include Phlex::Rails::Layout

		def view_template(&)
			html do
				head { yield(:head) }
				body(&)
			end
		end
	end

	class CallingLayout < Phlex::HTML
		include Phlex::Rails::Layout

		def view_template(&)
			html do
				head { turbo_refreshes_with(method: :morph, scroll: :preserve) }
				body(&)
			end
		end
	end

	class Refreshing < Phlex::HTML
		include Phlex::Rails::Helpers::TurboRefreshesWith

		def view_template
			turbo_refreshes_with(method: :morph, scroll: :preserve)
			h1 { "Hello" }
		end
	end

	class Nesting < Phlex::HTML
		def view_template
			main { render Refreshing.new }
		end
	end

	class Plain < Phlex::HTML
		def view_template
			h1 { "Hello" }
		end
	end

	YieldingController = Class.new(ActionController::Base) do
		helper TurboDriveHelper
		layout -> { YieldingLayout }
	end

	CallingController = Class.new(ActionController::Base) do
		helper TurboDriveHelper
		layout -> { CallingLayout }
	end

	ERBController = Class.new(ActionController::Base) do
		helper TurboDriveHelper
		layout "turbo_refreshes_with"
	end

	META = %(<meta name="turbo-refresh-method" content="morph"><meta name="turbo-refresh-scroll" content="preserve">)

	test "a view provides the meta tags to a Phlex layout’s head" do
		assert_equal YieldingController.render(Refreshing.new), %(<html><head>#{META}</head><body><h1>Hello</h1></body></html>)
	end

	test "a nested component provides the meta tags to a Phlex layout’s head" do
		assert_equal YieldingController.render(Nesting.new), %(<html><head>#{META}</head><body><main><h1>Hello</h1></main></body></html>)
	end

	test "a view provides the meta tags to an ERB layout’s head" do
		assert_equal ERBController.render(Refreshing.new), %(<html><head>#{META}</head><body><h1>Hello</h1></body></html>\n)
	end

	test "a Phlex layout outputs the meta tags where it calls the helper" do
		assert_equal CallingController.render(Plain.new), %(<html><head>#{META}</head><body><h1>Hello</h1></body></html>)
	end
end
