# frozen_string_literal: true

# The Rails helpers that are useful when rendering a layout. These are included
# into every class that includes `Phlex::Rails::Layout`, but you can also include
# this module on its own.
module Phlex::Rails
	module Layout::Helpers
		include Helpers::CSPMetaTag
		include Helpers::CSRFMetaTags
		include Helpers::FaviconLinkTag
		include Helpers::PreloadLinkTag
		include Helpers::StylesheetLinkTag
		include Helpers::ActionCableMetaTag
		include Helpers::AutoDiscoveryLinkTag
		include Helpers::JavaScriptIncludeTag
		include Helpers::JavaScriptImportmapModulePreloadTags
		include Helpers::JavaScriptImportmapTags
		include Helpers::JavaScriptImportModuleTag
		include Helpers::JavaScriptInlineImportmapTag
		include Helpers::JavaScriptModulePreloadTag
		include Helpers::TurboRefreshMethodTag
		include Helpers::TurboRefreshScrollTag
		include Helpers::TurboRefreshesWith
		include Helpers::TurboExemptsPageFromCacheTag
		include Helpers::TurboExemptsPageFromPreviewTag
		include Helpers::TurboPageRequiresReloadTag
	end
end
