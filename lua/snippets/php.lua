local ls = require("luasnip")
local s = ls.snippet
local t = ls.text_node
local i = ls.insert_node

-- Custom PHP snippets.
-- Triggers are selected to complement and deliberately override/extend friendly-snippets.
-- High priority (2000) ensures intentional local custom snippets take precedence.
local function snip(trig, nodes, desc)
    return s({ trig = trig, priority = 2000, desc = desc }, nodes)
end

return {
    -- PHP opening tag
    snip("php", {
        t({ "<?php", "", "" }),
        i(0),
    }, "PHP opening tag"),

    -- Strict types declaration
    snip("strict", {
        t({ "<?php", "", "declare(strict_types=1);", "", "" }),
        i(0),
    }, "PHP strict types declaration"),

    -- Echo statement
    snip("ech", {
        t("echo "),
        i(1, "$var"),
        t(";"),
    }, "Echo statement"),

    -- Function declaration with typehints
    snip("fn", {
        t("function "),
        i(1, "name"),
        t("("),
        i(2, "$params"),
        t("): "),
        i(3, "void"),
        t({ " {", "    " }),
        i(0),
        t({ "", "}" }),
    }, "Function declaration with types"),

    -- Conditional (if statement)
    snip("iff", {
        t("if ("),
        i(1, "$condition"),
        t({ ") {", "    " }),
        i(0),
        t({ "", "}" }),
    }, "If conditional block"),

    -- Foreach loop with key-value binding
    snip("forek", {
        t("foreach ("),
        i(1, "$iterable"),
        t(" as "),
        i(2, "$key"),
        t(" => "),
        i(3, "$value"),
        t({ ") {", "    " }),
        i(0),
        t({ "", "}" }),
    }, "Foreach key-value loop"),

    -- Class declaration with constructor property promotion
    snip("cls", {
        t("class "),
        i(1, "ClassName"),
        t({ "", "{", "    public function __construct(", "        " }),
        i(2, "public readonly string $id"),
        t({ "", "    ) {", "    }", "}" }),
    }, "Class declaration with promoted properties"),

    -- Try / Catch block
    snip("tryc", {
        t({ "try {", "    " }),
        i(1),
        t({ "", "} catch (" }),
        i(2, "Throwable"),
        t(" $"),
        i(3, "e"),
        t({ ") {", "    " }),
        i(0),
        t({ "", "}" }),
    }, "Try-catch block"),

    -- PHPDoc function template
    snip("docf", {
        t({ "/**", " * " }),
        i(1, "Function description."),
        t({ "", " *", " * @param " }),
        i(2, "string"),
        t(" $"),
        i(3, "param"),
        t({ "", " * @return " }),
        i(4, "void"),
        t({ "", " * @throws " }),
        i(5, "Exception"),
        t({ "", " */" }),
    }, "PHPDoc function template"),
}
