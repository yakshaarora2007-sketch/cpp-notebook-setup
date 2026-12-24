// Notebook semantics on top of clang-repl. Rewrites each cell before it is compiled:
//  * a cell that defines main() also runs it;
//  * re-running a cell works: unchanged functions/types are kept, variables are re-initialised in
//    place, changed definitions go into a new nested namespace that shadows the old ones;
//  * a trailing expression without ';' is displayed.
// If the text cannot be understood it is passed to the compiler untouched.
#pragma once
#include <algorithm>
#include <cstring>
#include <functional>
#include <map>
#include <set>
#include <string>
#include <vector>
namespace cells {
using std::string; using std::vector;
struct Tok { char k; string s; size_t b, e; };       // k: i ident, n number, s string/char, p punctuation
enum Kind { Directive, Var, Const, Func, Type, Other, Std, Stmt, Raw, Cond };
struct Chunk { Kind kind = Raw; string text; int line = 1, col = 0; vector<Tok> t; vector<string> names, extra; std::set<string> locals; int name_tok = -1; bool semi = false, bind = false, control = false; };

inline bool idc(char c) { return isalnum((unsigned char)c) || c == '_' || (c & 0x80); }
inline string g_why;      // why split() rejected a cell
inline bool fail(const string& c, size_t at, const string& m) { size_t ln = 1 + std::count(c.begin(), c.begin() + std::min(at, c.size()), '\n'), b = at ? c.rfind('\n', at - 1) : string::npos; b = b == string::npos ? 0 : b + 1; g_why = "cell:" + std::to_string(ln) + ":" + std::to_string(at - b + 1) + ": error: " + m + "\n    " + c.substr(b, c.find('\n', at) - b) + "\n    " + string(at - b, ' ') + "^\n"; return false; }
inline bool lex(const string& c, vector<Tok>& out, vector<std::pair<size_t, size_t>>& dirs) {
    size_t i = 0, n = c.size(); bool bol = true;
    while (i < n) {
        char ch = c[i];
        if (ch == '\n') { bol = true; ++i; continue; }
        if (isspace((unsigned char)ch)) { ++i; continue; }
        if (c.compare(i, 2, "//") == 0) { while (i < n && c[i] != '\n') ++i; continue; }
        if (c.compare(i, 2, "/*") == 0) { auto e = c.find("*/", i + 2); if (e == string::npos) return fail(c, i, "this /* comment is never closed"); i = e + 2; continue; }
        if (ch == '#' && bol) { size_t b = i; while (i < n && c[i] != '\n') { if (c[i] == '\\' && i + 1 < n) ++i; if (c[i] == '\r' && i + 1 < n && c[i + 1] == '\n' && c[i - 1] == '\\') ++i; ++i; } dirs.push_back({ b, i }); out.push_back({ '#', c.substr(b, i - b), b, i }); continue; }
        bol = false; size_t b = i;
        if (idc(ch) && !isdigit((unsigned char)ch)) {
            while (i < n && idc(c[i])) ++i; string w = c.substr(b, i - b);
            if (i < n && c[i] == '"' && (w == "R" || w == "LR" || w == "uR" || w == "UR" || w == "u8R")) {
                auto p = c.find('(', i); if (p == string::npos) return false; string end = ")" + c.substr(i + 1, p - i - 1) + "\"";
                auto e = c.find(end, p); if (e == string::npos) return false; i = e + end.size(); out.push_back({ 's', c.substr(b, i - b), b, i }); continue;
            }
            if (i < n && (c[i] == '"' || c[i] == '\'') && (w == "L" || w == "u" || w == "U" || w == "u8")) ch = c[i]; else { out.push_back({ 'i', w, b, i }); continue; }
        }
        if (ch == '"' || ch == '\'') { ++i; while (i < n && c[i] != ch) { if (c[i] == '\n') return fail(c, b, "missing closing quote"); i += c[i] == '\\' ? 2 : 1; } if (i >= n) return fail(c, b, "missing closing quote"); ++i; out.push_back({ 's', c.substr(b, i - b), b, i }); continue; }
        if (isdigit((unsigned char)ch) || (ch == '.' && i + 1 < n && isdigit((unsigned char)c[i + 1]))) {
            while (i < n && (idc(c[i]) || c[i] == '.' || (c[i] == '\'' && i + 1 < n && idc(c[i + 1])) || ((c[i] == '+' || c[i] == '-') && strchr("eEpP", c[i - 1]) && !(c[b] == '0' && b + 1 < n && (c[b + 1] | 32) == 'x' && (c[i - 1] | 32) == 'e')))) ++i;
            out.push_back({ 'n', c.substr(b, i - b), b, i }); continue;
        }
        static const char* ops[] = { "<<=", ">>=", "<=>", "...", "->*", "::", "->", "++", "--", "<<", "<=", ">=", "==", "!=", "&&", "||", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=" };
        size_t l = 1; for (auto o : ops) if (c.compare(i, strlen(o), o) == 0) { l = strlen(o); break; }
        i += l; out.push_back({ 'p', c.substr(b, l), b, i });      // ">>" is left as two tokens for templates
    }
    return true;
}
inline bool in(const string& s, std::initializer_list<const char*> l) { for (auto x : l) if (s == x) return true; return false; }
inline bool is_control(const string& s) { return in(s, { "if", "else", "for", "while", "do", "switch", "try", "catch", "return", "goto", "break", "continue", "throw", "delete", "new", "case", "default", "co_await", "co_return", "this", "sizeof", "true", "false", "nullptr", "static_cast", "dynamic_cast", "const_cast", "reinterpret_cast", "typeid" }); }
inline bool is_spec(const string& s) { return in(s, { "static", "const", "constexpr", "constinit", "consteval", "inline", "unsigned", "signed", "long", "short", "int", "char", "bool", "float", "double", "void", "auto", "volatile", "typename", "thread_local", "wchar_t", "char8_t", "char16_t", "char32_t", "decltype", "explicit", "virtual", "friend", "alignas", "extern", "register" }); }
inline bool is_keyword(const string& s) { return is_control(s) || is_spec(s) || in(s, { "struct", "class", "union", "enum", "template", "using", "namespace", "typedef", "operator", "public", "private", "protected", "and", "or", "not", "concept", "requires", "noexcept", "override", "final", "static_assert", "asm", "__asm__" }); }
inline size_t match(const vector<Tok>& t, size_t i) {      // index of the bracket closing t[i]
    int d = 0; for (; i < t.size(); ++i) { if (t[i].k != 'p') continue; auto& s = t[i].s; if (s == "(" || s == "[" || s == "{") ++d; else if ((s == ")" || s == "]" || s == "}") && --d == 0) return i; } return t.size();
}
inline size_t match_angle(const vector<Tok>& t, size_t i) {
    int d = 0; for (; i < t.size(); ++i) { if (t[i].k != 'p') continue; auto& s = t[i].s; if (s == "<") ++d; else if (s == ">") { if (--d == 0) return i; } else if (s == "(" || s == "[" || s == "{") i = match(t, i); else if (s == ";" || s == "<<" || s == "&&" || s == "||") return t.size(); } return t.size();
}
inline size_t skip_template(const vector<Tok>& t, size_t i) {
    while (i < t.size() && t[i].s == "template" && i + 1 < t.size() && t[i + 1].s == "<") { auto e = match_angle(t, i + 1); if (e >= t.size()) break; i = e + 1; } return i;
}
inline size_t find0(const vector<Tok>& t, size_t i, std::initializer_list<const char*> l) {
    for (; i < t.size(); ++i) { if (t[i].k == 'p' && in(t[i].s, l)) return i; if (t[i].k == 'p' && in(t[i].s, { "(", "[", "{" })) { i = match(t, i); } } return t.size();
}
// End of the type at t[i] (exclusive), or npos if t[i..] does not start with "type declarator".
inline size_t declarator_start(const vector<Tok>& t, size_t i) {
    size_t n = t.size(); bool have = false;
    while (i < n) {
        auto& s = t[i].s;
        if (s == "[" && i + 1 < n && t[i + 1].s == "[") { i = match(t, i) + 1; continue; }
        if (in(s, { "struct", "class", "enum", "union" })) { ++i; continue; }
        if (s == "decltype" || s == "alignas") { i = match(t, i + 1) + 1; have = have || s == "decltype"; continue; }
        if (is_spec(s)) { if (in(s, { "unsigned", "signed", "long", "short", "int", "char", "bool", "float", "double", "void", "auto", "wchar_t", "char8_t", "char16_t", "char32_t" })) have = true; ++i; continue; }
        if (t[i].k == 'i' && !have && !is_keyword(s)) {
            for (;;) { ++i; if (i < n && t[i].s == "<") { auto e = match_angle(t, i); if (e >= n) return string::npos; i = e + 1; } if (i + 1 < n && t[i].s == "::" && t[i + 1].k == 'i') { ++i; continue; } break; }
            have = true; continue;
        }
        if (s == "::" && !have) { ++i; continue; }
        break;
    }
    if (!have) return string::npos;
    while (i < n && (in(t[i].s, { "*", "&", "&&", "const" }))) ++i;
    return i < n ? i : string::npos;
}
inline void classify(Chunk& c) {
    auto& t = c.t; size_t n = t.size();
    if (t[0].k == '#') { c.kind = Directive; return; }
    c.semi = t.back().s == ";"; bool block = t.back().s == "}";
    size_t i = skip_template(t, 0); if (i >= n) { c.kind = Other; return; }
    const string& f = t[i].s;
    if (f == "namespace") { c.kind = i + 1 < n && t[i + 1].s == "std" ? Std : Other; if (find0(t, i, { "=" }) < n) c.kind = Other; if (c.kind == Other && i + 1 < n && t[i + 1].k == 'i') c.extra = { t[i + 1].s }; return; }
    if (f == "using") { c.kind = Other; if (i + 2 < n && t[i + 2].s == "=") { c.kind = Type; c.names = { t[i + 1].s }; } return; }
    if (f == "concept") { c.kind = Type; c.names = { t[i + 1].s }; return; }
    if (f == "typedef") { c.kind = Type; if (n > 2 && t[n - 2].k == 'i') c.names = { t[n - 2].s }; else c.kind = Other; return; }
    if (in(f, { "extern", "static_assert", "asm", "__asm__", "friend" }) || (f == "inline" && t[i + 1].s == "namespace")) { c.kind = Other; return; }
    if (f == "{") { c.kind = Stmt; c.control = true; return; }
    if (is_control(f)) { c.kind = Stmt; c.control = !in(f, { "this", "sizeof", "true", "false", "nullptr", "static_cast", "dynamic_cast", "const_cast", "reinterpret_cast", "typeid", "new" }); return; }
    if (in(f, { "struct", "class", "union", "enum" })) {
        size_t br = find0(t, i, { "{", "(", "=", ";" });
        if (br < n && t[br].s == "{") {
            size_t j = i + 1; if (t[j].s == "class" || t[j].s == "struct") ++j; while (j < br && t[j].s == "[") j = match(t, j) + 1; if (t[j].s == "alignas") j = match(t, j + 1) + 1;
            if (t[j].k != 'i') { c.kind = Other; return; }
            c.kind = Type; c.names = { t[j].s }; size_t e = match(t, br);
            if (f == "enum" && t[i + 1].s != "class" && t[i + 1].s != "struct") for (size_t q = br + 1; q < e; q = find0(t, q, { "," }) + 1) if (t[q].k == 'i') c.extra.push_back(t[q].s); for (size_t q = e + 1; q < n; ++q) if (t[q].k == 'i') { c.kind = Var; c.bind = true; c.names.push_back(t[q].s); break; }
            return;
        }
        if (br == i + 2 && t[br].s == ";") { c.kind = Other; return; }      // forward declaration
    }
    size_t par = find0(t, i, { "(", "=", "{", ";" });
    size_t opx = n; for (size_t q = i; q < n && q < par + 1; ++q) if (t[q].s == "operator") { opx = q; break; }
    if (opx < n) { par = opx + 1; if (t[par].s == "(") par += 2; while (par < n && t[par].s != "(") ++par; }
    if (block && par < n && t[par].s == "(" && par > i && t[0].s != "[" && (opx < n || t[par - 1].k == 'i' || t[par - 1].s == ">")) {
        size_t body = find0(t, match(t, par) + 1, { "{", "=" });
        if (body < n && t[body].s == "{") {
            c.kind = Func; string nm; size_t b = opx < n ? opx : par - 1; if (opx == n) c.name_tok = (int)b; for (size_t q = b; q < par; ++q) nm += t[q].s;
            while (b >= i + 2 && t[b - 1].s == "::") { nm = t[b - 2].s + "::" + nm; b -= 2; c.name_tok = -1; }
            size_t pe = match(t, par); string sig = nm + "("; for (size_t q = par + 1; q < pe;) {      // parameter types only: renaming a parameter keeps the signature
                size_t z = q; int ang = 0; for (; z < pe; ++z) { auto& y = t[z].s; if (t[z].k != 'p') continue; if (y == "<") ++ang; else if (y == ">") --ang; else if (in(y, { "(", "[", "{" })) z = match(t, z); else if (y == "," && ang <= 0) break; }
                size_t v = q; while (v < z && t[v].s != "=") ++v; size_t nm2 = v; if (v > q + 1) { size_t l = v - 1; while (l > q && t[l].s == "]") { while (l > q && t[l].s != "[") --l; if (l > q) --l; } if (l > q && t[l].k == 'i' && !is_keyword(t[l].s) && !in(t[l - 1].s, { "::", "const", "volatile", "struct", "class", "enum", "typename" })) { nm2 = l; c.locals.insert(t[l].s); } }
                for (size_t r = q; r < v; ++r) if (r != nm2) sig += t[r].s + " "; if (z < pe) sig += ", "; q = z + 1;
            } for (size_t q = pe + 1; q < body; ++q) if (t[q].s == "const") sig += "const";
            for (size_t q = body + 1; q + 1 < n; ++q) if (t[q].k == 'i' && !is_keyword(t[q].s) && t[q - 1].k == 'i' && (!is_keyword(t[q - 1].s) || (is_spec(t[q - 1].s) && t[q - 1].s != "const")) && in(t[q + 1].s, { "=", ";", ",", "(", "{", "[", ":", ")" })) c.locals.insert(t[q].s);
            c.locals.erase(nm); c.names = { nm, sig }; return;
        }
    }
    if (f == "[" && n > i + 1 && t[i + 1].s != "[") { c.kind = Stmt; return; }
    size_t d = declarator_start(t, i);
    if (d != string::npos && c.semi) {
        bool cst = false; for (size_t q = i; q < d; ++q) if (t[q].s == "constexpr" || (t[q].s == "const" && !(d > 0 && t[d - 1].s == "*"))) cst = true;
        bool is_auto = false; for (size_t q = i; q < d; ++q) is_auto |= t[q].s == "auto";
        if (t[d].s == "[" && is_auto) { c.kind = Var; c.bind = true; for (size_t q = d + 1; q < match(t, d); ++q) if (t[q].k == 'i') c.names.push_back(t[q].s); return; }
        if (t[d].k == 'i' && !is_keyword(t[d].s) && d + 1 < n && in(t[d + 1].s, { "=", ";", ",", "(", "{", "[" })) {
            c.kind = cst ? Const : Var; c.names.push_back(t[d].s);
            for (size_t q = find0(t, d + 1, { "," }); q < n; q = find0(t, q + 1, { "," })) { size_t r = q + 1; while (r < n && in(t[r].s, { "*", "&" })) ++r; if (r + 1 < n && t[r].k == 'i' && !is_keyword(t[r].s) && in(t[r + 1].s, { "=", ";", ",", "(", "{", "[" })) c.names.push_back(t[r].s); }
            return;
        }
        if (d < n && (t[d].s == "(" || t[d].s == "operator" || (t[d].k == 'i' && d + 1 < n && t[d + 1].s == "::")) && is_spec(f) && !(t[d].s == "(" && d == i + 1 && f != "auto")) { c.kind = Other; return; }
        if (t[d].k == 'i' && d + 1 < n && t[d + 1].s == "::") { c.kind = Func; string nm = t[d].s + "::" + (d + 2 < n ? t[d + 2].s : ""); c.names = { nm, nm + "()" }; return; }   // static member definition
    }
    if (d != string::npos && is_spec(f) && !(d == i + 1 && t[d].s == "(") && !(d == i + 1 && t[d].s == "{")) { c.kind = Other; return; }
    c.kind = Stmt;
}
inline bool split(const string& code, vector<Chunk>& out) {
    g_why.clear(); vector<Tok> t; vector<std::pair<size_t, size_t>> dirs; if (!lex(code, t, dirs)) return false;
    size_t i = 0, n = t.size();
    { vector<size_t> st; for (size_t q = 0; q < n; ++q) { auto& x = t[q]; if (x.k != 'p') continue; if (in(x.s, { "(", "[", "{" })) st.push_back(q); else if (in(x.s, { ")", "]", "}" })) {
        if (st.empty()) return fail(code, x.b, "extra '" + x.s + "'"); char o = t[st.back()].s[0], want = o == '(' ? ')' : o == '[' ? ']' : '}'; if (x.s[0] != want) return fail(code, x.b, string("expected '") + want + "' before '" + x.s + "' (to match the '" + o + "' on line " + std::to_string(1 + std::count(code.begin(), code.begin() + t[st.back()].b, '\n')) + ")"); st.pop_back(); } }
      if (!st.empty()) return fail(code, t[st.back()].b, "this '" + t[st.back()].s + "' is never closed"); }
    while (i < n) {
        size_t s = i, e = i;
        auto dir = [](const Tok& x) { size_t p = x.s.find_first_not_of("# \t"); return x.k != '#' || p == string::npos ? 0 : x.s.compare(p, 2, "if") == 0 ? 1 : x.s.compare(p, 5, "endif") == 0 ? -1 : 0; };
        if (dir(t[i]) == 1) {       // #if ... #endif is kept together
            int d = 0; for (; e < n; ++e) if ((d += dir(t[e])) == 0) break; if (e >= n) return fail(code, t[s].b, "this #if has no #endif"); ++e;
            Chunk c; c.kind = Cond; c.semi = true; for (size_t q = s; q < e; ++q) c.t.push_back(t[q]);
            c.text = code.substr(t[s].b, t[e - 1].e - t[s].b); c.line = 1 + (int)std::count(code.begin(), code.begin() + t[s].b, '\n');
            size_t p1 = c.text.find('\n'), p2 = c.text.rfind('\n'); vector<Chunk> in_; string mid = p1 < p2 ? c.text.substr(p1, p2 - p1) : "";
            for (size_t q = 0; (q = mid.find('#', q)) != string::npos; ++q) { size_t e2 = mid.find('\n', q); for (size_t z = q; z < e2 && z < mid.size(); ++z) if (mid.compare(q, 8, "#include")) mid[z] = ' '; }
            if (split(mid, in_)) for (auto& x : in_) { if (x.kind == Stmt) c.control = true; if (x.kind == Directive) c.bind = true; if (x.kind == Func && x.names[0] == "main") c.names = { "main" }; }
            out.push_back(std::move(c)); i = e; continue;
        }
        if (t[i].k == '#') e = i + 1;
        else {
            size_t h = skip_template(t, i); bool ctl = is_control(t[h < n ? h : i].s), rec = h < n && in(t[h].s, { "struct", "class", "union", "enum", "typedef" }), eq = false, paren = false;
            for (; e < n; ++e) {
                auto& x = t[e]; if (x.k == '#') { if (e > s) break; }
                if (x.k != 'p') { if (x.s == "operator" && e + 1 < n) ++e; continue; }
                if (x.s == ";") { ++e; break; }
                if (x.s == "=") eq = true;
                if (x.s == "(" || x.s == "[") { if (x.s == "(") paren = true; e = match(t, e); if (e >= n) return false; continue; }
                if (x.s == "{") {
                    e = match(t, e); if (e >= n) return false;
                    bool more = e + 1 < n && t[e + 1].k == 'p' && in(t[e + 1].s, { ";", ",", ".", "->", "(", "[", "=", "<<" });
                    if (ctl || (!eq && !(rec && !paren) && (paren || !more))) { ++e; break; }
                }
            }
        }
        Chunk c; for (size_t q = s; q < e; ++q) c.t.push_back(t[q]);
        size_t b = t[s].b, en = t[e - 1].e; c.text = code.substr(b, en - b);
        for (size_t q = 0; q < b; ++q) if (code[q] == '\n') { ++c.line; c.col = 0; } else ++c.col;
        classify(c); if (e == s) return false; i = e;
        if (!out.empty() && c.kind == Stmt && out.back().kind == Stmt && (c.t[0].s == "else" || c.t[0].s == "catch" || (out.back().t[0].s == "do" && c.t[0].s == "while" && out.back().t.back().s == "}"))) {
            auto& p = out.back(); p.text += string(1, '\n') + "#line " + std::to_string(c.line) + "\n" + string(c.col, ' ') + c.text; for (auto& x : c.t) p.t.push_back(x); p.semi = c.semi; continue;
        }
        out.push_back(std::move(c));
    }
    return true;
}
struct State {
    int mains = 0; string main_call; inline static int next_id = 0; std::map<string, int> ver; std::map<string, Kind> kinds;
    std::map<string, std::map<string, int>> defs;    // normalised text -> versions of the names it used
    std::map<string, string> where;                  // name -> namespace holding its current definition ("" = global)
    std::set<string> spaces;                         // which of those names are themselves namespaces
    vector<Chunk> live;                              // definitions in effect, in order
    std::set<string> shadowed;                       // functions with an older definition elsewhere
};
// One cell becomes one or more steps, each compiled separately. clang-repl forgets a namespace when a step that
// reopens it fails to compile, so includes get steps of their own and no namespace is ever opened twice.
struct Step { string code; bool runs = false; State after; };
struct Plan { vector<Step> steps; bool reinit = false, show = false; vector<string> updated; };
inline string norm(const Chunk& c) { string s; for (auto& x : c.t) s += x.s + " "; return s; }
inline string spaces(int n) { return string(n > 0 ? n : 0, ' '); }
// Text of a chunk with calls adapted: main -> current main, shadowed functions called without ADL.
inline string adapt(const Chunk& c, const State& st, const string& main_name) {
    string r; size_t base = c.t.empty() ? 0 : c.t[0].b, pos = 0; if (c.text.find("\n#line ") != string::npos && c.control) base = 0;
    if (base == 0 && c.control && c.text.find("\n#line ") != string::npos) return c.text;   // merged if/else etc.
    for (size_t q = 0; q < c.t.size(); ++q) {
        auto& x = c.t[q]; if (x.k != 'i' || (int)q == c.name_tok || q + 1 >= c.t.size() || c.t[q + 1].s != "(") continue;
        if (q && (in(c.t[q - 1].s, { ".", "->", "::" }) || (c.t[q - 1].k == 'i' && !is_keyword(c.t[q - 1].s)) || is_spec(c.t[q - 1].s))) continue;
        string rep; if (x.s == "main" && !main_name.empty()) rep = main_name; else if (st.shadowed.count(x.s)) rep = "(" + x.s + ")"; else continue;
        r += c.text.substr(pos, x.b - base - pos) + rep; pos = x.e - base;
    }
    return r + c.text.substr(pos);
}
inline string qualify(const Chunk& c, const State& st) {      // for code emitted outside the cell namespaces
    string r; size_t base = c.t[0].b, pos = 0;
    for (size_t q = 0; q < c.t.size(); ++q) { auto& x = c.t[q]; auto w = st.where.find(x.s); if (x.k != 'i' || w == st.where.end() || w->second.empty() || (q && in(c.t[q - 1].s, { ".", "->", "::" }))) continue;
        r += c.text.substr(pos, x.b - base - pos) + "::" + w->second + "::" + x.s; pos = x.e - base; }
    return r + c.text.substr(pos);
}
inline bool is_op(const string& n) { return n.rfind("operator", 0) == 0 && n.size() > 8 && !idc(n[8]); }
inline string owner(const Chunk& c) { if (c.kind != Func) return ""; auto p = c.names[0].find("::"); return p == string::npos ? "" : c.names[0].substr(0, p); }   // class of a member defined outside it
struct Planner {
    const vector<Chunk>& cs; const State& in_st; const bool force, deps; Plan& p; State& st; bool ns = false, need_ns = false;
    string body, stmts, path; std::set<string> used, fresh, defined, changed; std::map<string, string> where0;
    static string at(const Chunk& c, bool old = false) { return "\n#line " + std::to_string(old ? 1 : c.line) + (old ? " \"earlier cell\"\n" : " \"cell\"\n") + spaces(old ? 0 : c.col); }
    bool uses(const Chunk& c, const std::set<string>& n) const { for (auto& x : c.t) if (x.k == 'i' && n.count(x.s) && !c.locals.count(x.s)) return true; return false; }
    bool same(const Chunk& c) const { auto it = st.defs.find(norm(c)); if (it == st.defs.end()) return false; for (auto& [k, v] : it->second) { auto j = st.ver.find(k); if ((j == st.ver.end() ? 0 : j->second) != v) return false; } return true; }
    bool in_cell(const Chunk& l) const { for (auto& c : cs) { if (norm(c) == norm(l)) return true; if (c.kind == Func) { if (l.kind == Func && c.names == l.names) return true; } else for (auto& a : c.names) for (auto& b : l.names) if (a == b) return true; } return false; }
    void record(const Chunk& c) {
        auto put = [&](const string& n) { ++st.ver[n]; st.where[n] = path; defined.insert(n); fresh.insert(n); };
        for (auto& n : c.names) { put(n); st.kinds[n] = c.kind; st.spaces.erase(n); } for (auto& n : c.extra) { put(n); if (c.kind == Other) st.spaces.insert(n); else st.spaces.erase(n); }
        auto& m = st.defs[norm(c)]; m.clear(); for (auto& x : c.t) if (x.k == 'i' && !c.locals.count(x.s)) if (auto j = st.ver.find(x.s); j != st.ver.end()) m[x.s] = j->second;     // unknown names were local
        if (c.kind == Func || c.kind == Type || c.kind == Const || c.kind == Std || (c.kind == Other && !c.extra.empty())) {
            st.live.erase(std::remove_if(st.live.begin(), st.live.end(), [&](const Chunk& o) { return norm(o) == norm(c) || (!c.names.empty() && (o.names == c.names || (o.kind != Func && !o.names.empty() && o.names[0] == c.names[0]))); }), st.live.end()); st.live.push_back(c);
        }
    }
    void use(const Chunk& c) { for (size_t q = 0; q < c.t.size(); ++q) if (c.t[q].k == 'i' && !(q && in(c.t[q - 1].s, { ".", "->" }))) used.insert(c.t[q].s); }
    void begin() { body.clear(); stmts.clear(); used.clear(); defined.clear(); path = ns ? "__xcpp_" + std::to_string(++State::next_id) : ""; where0 = st.where; }
    void flush() { if (stmts.empty()) return; // A named function, not a lambda: clang crashes on some expressions in lambdas outside a function.
        string id = std::to_string(++State::next_id); body += "\nstatic void __xcpp_f" + id + "() {" + stmts + "\n}\nstatic int __xcpp_s" + id + " = (__xcpp_f" + id + "(), 0);\n"; stmts.clear(); }
    void end() {
        flush(); if (body.empty()) return; string code;
        if (ns) {
            string imp; std::map<string, bool> ops; for (auto& [n, w] : where0) if (is_op(n) && n.find('(') == string::npos) { bool clash = false; for (auto& d : defined) clash |= d == n; if (!w.empty() && !clash) imp += "using ::" + w + "::" + n + ";\n"; if (!clash) ops[n] = true; }
            for (auto& n : used) { auto w = where0.find(n); if (w == where0.end() || w->second.empty() || defined.count(n) || n == "main" || is_op(n)) continue; imp += st.spaces.count(n) ? "namespace " + n + " = ::" + w->second + "::" + n + ";\n" : "using ::" + w->second + "::" + n + ";\n"; }
            code = "namespace " + path + " {\n" + imp + body + "\n}\n";
        } else code = body;
        p.steps.push_back({ code, true, st }); begin();
    }
    void outside(const string& code, bool runs = false) { end(); p.steps.push_back({ code, runs, st }); }
    string call_name() const { return st.main_call; }
    void emit(const Chunk& c, bool old = false) {
        flush(); use(c);
        if (c.kind == Func && ns && !is_op(c.names[0]) && owner(c).empty()) {      // keep the overload set together
            auto live = st.live; for (auto& l : live) if (l.kind == Func && l.names[0] == c.names[0] && l.names != c.names && !fresh.count(l.names[1]) && !in_cell(l)) { use(l); body += at(l, true) + adapt(l, st, "") + "\n"; record(l); st.shadowed.insert(l.names[0]); }
        }
        body += at(c, old) + adapt(c, st, call_name()) + "\n"; record(c);
    }
    void emit_std(const Chunk& c, bool old = false) { string tx = qualify(c, st); auto keep = path; path = ""; record(c); path = keep; outside(at(c, old) + tx + "\n"); }
    // Definitions from other cells that use something redefined here are compiled again against the new version.
    void refresh() {
        if (!deps) changed.clear(); if (changed.empty()) return; auto live = st.live;
        for (auto& l : live) {
            if (!uses(l, changed) || in_cell(l) || (l.kind == Func && fresh.count(l.names[1]))) continue;
            if (l.kind == Std) { emit_std(l, true); continue; }
            if (l.kind == Func) st.shadowed.insert(l.names[0]);
            emit(l, true); p.updated.push_back(l.names.empty() ? "namespace" : l.names[0]); for (auto& n : l.names) changed.insert(n); for (auto& n : l.extra) changed.insert(n);
        }
        changed.clear();
    }
    void walk() {
        st = in_st; p.steps.clear(); p.updated.clear(); p.reinit = p.show = false; fresh.clear(); changed.clear(); bool call = false; string args; begin();
        std::set<string> moved; for (auto& [n, w] : in_st.where) if (!w.empty()) moved.insert(n);
        for (size_t i = 0; i < cs.size(); ++i) {
            auto& c = cs[i]; const bool last = i + 1 == cs.size();
            if (c.kind == Directive) { outside(at(c) + c.text + "\n"); continue; }
            if (uses(c, moved)) need_ns = true;
            for (auto& m : moved) if (is_op(m)) need_ns = true;
            if (c.kind == Cond) {
                bool m = !c.names.empty(); string tx = c.text; use(c);
                if (m) { string nm = "__xcpp_main_" + std::to_string(st.mains = ++State::next_id); tx = "\n#define main " + nm + at(c) + tx + "\n#undef main\n"; call = true; args = "()"; st.main_call = (ns ? "::" + path : "") + "::" + nm; } else tx = at(c) + tx + "\n";
                if (c.bind) outside(tx); else if (c.control) stmts += tx; else { flush(); body += tx; } continue;
            }
            if (c.kind == Func && c.names[0] == "main") {
                refresh(); flush(); use(c); string nm = "__xcpp_main_" + std::to_string(st.mains = ++State::next_id), tx = adapt(c, st, ""); size_t off = tx.find("main", c.t[c.name_tok].b - c.t[0].b); tx.replace(off, 4, nm);
                bool isvoid = false; for (int q = 0; q < c.name_tok; ++q) isvoid |= c.t[q].s == "void"; if (!isvoid) tx.insert(tx.rfind('}'), " return 0; ");
                st.main_call = (ns ? "::" + path : "") + "::" + nm; body += at(c) + tx + "\n"; call = true; string a = c.names[1].substr(5); args = a.empty() || a == "void " ? "()" : "(1, ::__xcpp::argv)"; continue;
            }
            if (c.kind == Stmt) {
                refresh(); use(c); for (size_t q = 0; q + 1 < c.t.size(); ++q) if (c.t[q].s == "main" && c.t[q + 1].s == "(") call = false;
                string tx = adapt(c, st, call_name()); if (last && !c.semi && !c.control) { p.show = true; tx = "::__xcpp::show(((\n#line " + std::to_string(c.line) + " \"cell\"\n" + spaces(c.col) + tx + "\n), ::__xcpp::tag{}));"; }
                stmts += at(c) + tx; continue;
            }
            if (c.kind == Std) { if (!same(c)) emit_std(c); continue; }
            if (c.kind == Other && c.t[0].s == "using") { if (!same(c)) { outside(at(c) + qualify(c, st) + "\n"); record(c); } continue; }
            const string own = owner(c); bool known = false;
            for (auto& n : c.names) if (!fresh.count(n) && in_st.ver.count(n) && !(c.kind == Func && n == c.names[0])) known = true;
            if (c.kind == Func && in_st.ver.count(c.names[0]) && in_st.kinds.at(c.names[0]) != Func) known = true;
            if (c.kind == Other && force) for (auto& n : c.extra) if (in_st.ver.count(n)) known = true;
            if (c.kind != Var && !(force && !c.names.empty()) && same(c)) continue;                    // unchanged: keep the existing one
            if (c.kind == Var && known && !c.bind && !force) {
                refresh(); bool fn = in_st.kinds.count(c.names[0]) && in_st.kinds.at(c.names[0]) == Func, all = true; if (fn) continue;     // prototype of a function we already have
                for (auto& n : c.names) all &= in_st.ver.count(n) && !fresh.count(n) && in_st.kinds.at(n) == Var;
                if (auto it = st.defs.find(norm(c)); it != st.defs.end()) for (auto& [k, v] : it->second) { auto j = st.ver.find(k); if (j != st.ver.end() && j->second != v) all = false; }
                if (all) {
                    p.reinit = true; use(c); string x = "\n{", y; int k = 0; for (auto& n : c.names) { string o = "__xcpp_o" + std::to_string(k++); x += " auto& " + o + " = " + n + ";"; y += " ::__xcpp::reinit(" + o + ", " + n + ");"; }
                    stmts += x + " {" + at(c) + adapt(c, st, call_name()) + y + " } }"; continue;
                }
            }
            if (!own.empty() && in_st.ver.count(own) && !fresh.count(own) && known) {    // a member was edited: rebuild its class around it
                need_ns = true; auto live = st.live; for (auto& l : live) if (!in_cell(l) && ((l.kind == Type && l.names[0] == own) || owner(l) == own)) { emit(l, true); for (auto& n : l.names) changed.insert(n); }
            }
            if (c.kind == Other && !force) for (auto& n : c.extra) if (in_st.where.count(n) && (ns || !in_st.where.at(n).empty())) {    // extending a namespace: bring its earlier parts along
                need_ns = true; auto live = st.live; for (auto& l : live) if (l.kind == Other && l.extra == c.extra && !in_cell(l)) emit(l, true);
            }
            if (known) { need_ns = true; if (c.kind == Func) st.shadowed.insert(c.names[0]); for (auto& n : c.names) changed.insert(n); for (auto& n : c.extra) changed.insert(n); }
            emit(c);
        }
        refresh(); if (call) { auto n = st.main_call; stmts += "\n" + n + args + ";"; } end();
    }
};
inline void plan(const vector<Chunk>& cs, const State& in_st, bool force, Plan& p, bool deps = true) {
    State st; Planner w{ cs, in_st, force, deps, p, st }; w.need_ns = force; w.walk(); if (w.need_ns) { w.ns = true; w.walk(); }
}
}  // namespace cells
