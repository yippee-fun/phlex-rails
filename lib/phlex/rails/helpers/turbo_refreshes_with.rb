# frozen_string_literal: true

module Phlex::Rails::Helpers::TurboRefreshesWith
	# Turbo’s version calls `provide :head`, which only works before the layout yields `:head`.
	# Inside a Phlex layout, we output the meta tags directly instead.
	# [Turbo Docs](https://rubydoc.info/github/hotwired/turbo-rails/Turbo%2FDriveHelper:turbo_refreshes_with)
	def turbo_refreshes_with(method: :replace, scroll: :reset)
		case self
		in Phlex::Rails::Layout
			raw(view_context.turbo_refresh_method_tag(method))
			raw(view_context.turbo_refresh_scroll_tag(scroll))
		else
			view_context.turbo_refreshes_with(method:, scroll:)
		end

		nil
	end
end
