import Testing

@testable import FoxpinCore

struct RelativeSourceTests {
    @Test func vueOutsideConventionalFoldersRetainsOnlyASafeClientSuffix() {
        let relative = "client/workbench/cards/OrderOverview.vue"
        let absolute = "/Users/demo/checkout/" + relative + "?vue&type=style&scoped=abcdef00"
        let file = Privacy.source(.init(file: absolute, via: "type.__file"))
        #expect(file?.file == relative)
        #expect(Privacy.source(file) == file)
        #expect(Privacy.vueFile(absolute) == relative)
        #expect(Privacy.vueFile("client/domains/orders/components/Order.vue") == "domains/orders/components/Order.vue")
        for invalid in [
            "/Users/client/OrderOverview.vue", "/home/client/Person/Order.vue",
            "https://client/workbench/Order.vue", "../client/Order.vue", "client/Users/name/Order.vue",
            "client/secret/Cards.vue", "client/SessionKey.vue", "client/abc123456789xyz/Order.vue",
            "client/a/b/c/d/e/f/g/h/Order.vue", "node_modules/ui-kit/client/Order.vue",
            "client/node_modules/library/Order.vue", "client/.nuxt/Order.vue", "client/dist/Order.vue",
            "client/user@example.org/Order.vue", "client/ghp_sample123/Order.vue",
        ] {
            #expect(Privacy.vueFile(invalid) == nil, "\(invalid)")
        }
        #expect(Privacy.sourceFile("client/workbench/Panel.tsx", jsx: true) == nil)
    }

    @Test func nestedFeaturePathsStayRelativeAndStable() {
        for suffix in [
            "domains/funds/components/FundsWorkspaceScreen.vue",
            "src/domains/workflows/components/AgendaCalendarToolbar.vue",
            "app/modules/sales-v2/components/rows/Row.vue",
            "features/finance_2/components/Badge.vue",
            "resources/js/features/notes/components/Add.vue",
        ] {
            let raw = "/Users/fixture/Checkout/client/" + suffix + "?vue&type=script#dev"
            let location = SourceLocation(file: raw, line: 18, column: 7, via: "vue-tracer")
            let normalized = Privacy.source(location)
            #expect(normalized?.display == suffix + ":18:7")
            #expect(Privacy.source(normalized) == normalized)
            #expect(Privacy.vueFile(raw) == suffix)
        }
        let jsx = SourceLocation(
            file: #"C:\Users\client\Checkout\src\features\calendar\components\DatePicker.tsx"#,
            line: 42, via: "react-host-jsx")
        #expect(Privacy.source(jsx)?.display == "src/features/calendar/components/DatePicker.tsx:42")
    }

    @Test func featurePrefixCannotCaptureMachineOrCredentials() {
        for raw in [
            "/Users/domains/checkout/components/Panel.vue", "/HOME/features/checkout/components/Panel.vue",
            "/Volumes/modules/checkout/components/Panel.vue", "https://domains/checkout/components/Panel.vue",
            "//modules/checkout/components/Panel.vue", "domains/account.example.org/components/Panel.vue",
            "features/user:pass@dev/components/Panel.vue", "domains/credentials/components/Panel.vue",
            "modules/Token/components/Panel.vue", "domains/group/project/components/Panel.vue",
            "src/domains/Me%40example.org/components/Panel.vue",
        ] {
            #expect(Privacy.vueFile(raw) == "components/Panel.vue")
        }
        #expect(
            Privacy.vueFile("/Users/src/domains/funds/components/Panel.vue") == "domains/funds/components/Panel.vue")
        #expect(Privacy.vueFile("/home/components/checkout/Panel.vue") == nil)
        #expect(Privacy.vueFile("src/domains/../components/Panel.vue") == nil)
        #expect(
            Privacy.vueFile("https://user:pass@host.test/src/domains/funds/components/Panel.vue?key=hidden")
                == "src/domains/funds/components/Panel.vue")
    }

    @Test func sensitiveOrOpaqueFeatureKeepsOnlyTheComponent() {
        for segment in [
            "ghp_sample1234", "token_Abc123", "FR76ABCD1234567", "api-key-xyz", "cookieJar", "API_KEY_x",
            "ABCDDEF0XXX", "aef123acdf", "ZxY7XwV8WuT9TsR1", "YZabcdefGHIjklmnOPQrstuv",
        ] {
            let raw = "src/domains/\(segment)/components/Panel.vue"
            let trace = SourceLocation(file: raw, line: 12, via: "vue-tracer")
            #expect(Privacy.vueFile(raw) == "components/Panel.vue")
            #expect(Privacy.source(trace)?.display == "components/Panel.vue:12")
        }
    }

    @Test func tracerRequiresAnApplicationVueSourceAndLine() {
        let path = "domains/funds/components/Panel.vue"
        func trace(_ file: String, _ line: Int?, _ column: Int? = nil) -> FoxpinCore.SourceLocation? {
            Privacy.source(.init(file: file, line: line, column: column, via: "vue-tracer"))
        }
        #expect(trace(path, 1)?.display == path + ":1")
        #expect(trace(path, 2_000_000, 2_000_000)?.display == path + ":2000000:2000000")
        #expect(trace(path, 2, 0)?.column == nil)
        #expect(trace(path, 2, 2_000_001)?.column == nil)
        #expect(trace(path, nil, 1) == nil)
        #expect(trace(path, 0) == nil)
        #expect(trace(path, 2_000_001) == nil)
        #expect(trace("node_modules/@nuxt/ui/" + path, 1) == nil)
        #expect(trace(#"C:\project\NODE_MODULES\demo\components\Panel.vue"#, 1) == nil)
        #expect(trace("src/components/Panel.tsx", 1) == nil)
        #expect(trace("src/../components/Panel.vue", 1) == nil)
        #expect(Privacy.source(.init(file: path, line: 1, via: "unknown")) == nil)
        #expect(Privacy.source(.init(file: path, line: 1, via: "type.__file"))?.display == path)
    }
}
