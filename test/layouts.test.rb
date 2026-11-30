# frozen_string_literal: true

class LayoutsTest < Quickdraw::Test
	EXPECTED_OUTPUT = <<~HTML
		<header>
			<h1>Content for header</h1>
		</header>
		<main>
			<h1>Hello</h1>
		</main>
	HTML

	test "phlex layout passed as a class" do
		output = render(template: "hello", layout: Components::Layout)

		assert_equivalent_html output, EXPECTED_OUTPUT
	end

	test "phlex layout passed as an instance" do
		output = render(template: "hello", layout: Components::Layout.new)

		assert_equivalent_html output, EXPECTED_OUTPUT
	end

	test "rendering a phlex layout from a component raises" do
		component = Class.new(Phlex::HTML) do
			def view_template
				render(Components::Layout.new) { h1 { "Hello" } }
			end
		end

		error = assert_raises(Phlex::ArgumentError) { render(component.new) }

		assert error.message.include?("Components::Layout includes Phlex::Rails::Layout")
	end

	test "rendering a phlex layout with content from a component raises" do
		component = Class.new(Phlex::HTML) do
			def view_template
				render(Components::Layout.with_content { h1 { "Hello" } })
			end
		end

		assert_raises(Phlex::ArgumentError) { render(component.new) }
	end

	test "rendering a phlex layout from erb raises" do
		error = assert_raises(ActionView::Template::Error) do
			render(inline: "<%= render Components::Layout.new do %><h1>Hello</h1><% end %>")
		end

		assert Phlex::ArgumentError === error.cause
	end

	test "rendering a phlex layout directly raises" do
		assert_raises(Phlex::ArgumentError) { Components::Layout.new.call }
	end
end
