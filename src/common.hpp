// Shared by every platform: turns a notebook cell into compiler steps, cleans up messages, and completes code.
// The including file provides run(code, messages) and pretty(symbol), and fills in `api`.
#pragma once
#include "cells.hpp"
#include <cstdio>
#include <cstdlib>
#include <iostream>
#include <stdexcept>
struct Api {        // the functions of CppInterOp that we call
    void* (*GetNamed)(const std::string&, void*); void* (*GetRet)(void*); void* (*GetPointee)(void*); void* (*GetScope)(void*);
    void (*GetMethods)(void*, std::vector<void*>&); std::string (*GetName)(void*); bool (*IsPublic)(void*); size_t (*NumBases)(void*);
    void* (*Base)(void*, size_t); void (*GetFields)(void*, std::vector<void*>&); bool (*IsPublicVar)(void*);
    void (*Complete)(std::vector<std::string>&, const char*, unsigned, unsigned);
};
static Api api;
static std::string& helper_dir() { static std::string d; return d; }     // a function: set before other globals are initialised
static void debug(const std::string& s) { static const char* p = getenv("CPP_NOTEBOOK_LOG"); if (p) if (FILE* f = fopen(p, "a")) { fprintf(f, "%s\n", s.c_str()); fclose(f); } }     // for bug reports
static int run(const std::string& code, std::string& err);
static std::string pretty(const std::string& symbol);
// After some errors clang-repl rejects the next input as well, without saying why. Nothing has run then, so try again.
static int run_again(const std::string& code, std::string& err) {
    int rc = 0; for (int i = 0; i < 4; ++i) { err.clear(); rc = run(code, err); if (!rc || err.find("error") != err.npos || err.find("Failed to execute") != err.npos) break; debug("silent failure, retrying"); } return rc;
}
static std::string tidy(const std::string& e) {       // drop clang-repl noise the user cannot act on
    std::string r; size_t p = 0; while (p < e.size()) { auto q = e.find('\n', p); if (q == std::string::npos) q = e.size(); auto l = e.substr(p, q - p); p = q + 1;
        if (auto k = l.find("Symbols not found: ["); k != std::string::npos) {
            if (e.find(": error:") != std::string::npos) continue;
            std::string w; for (size_t i = k + 20; i <= l.size(); ++i) { char ch = i < l.size() ? l[i] : ']'; if (ch == ' ' || ch == ',' || ch == ']') { if (!w.empty()) r += "error: undefined reference to '" + pretty(w) + "'\n"; w.clear(); if (ch == ']') break; } else w += ch; }
            continue;
        }
        if (l.rfind("Failed to execute via", 0) == 0) { if (e.find("error:") != std::string::npos) continue; r += "error: this cell depends on code that failed earlier; run the earlier cell again\n"; continue; }
        if (l.find("Failed to materialize symbols") != std::string::npos) continue;
        if (l.find("<<< inputs >>>") != std::string::npos || l.find("::process:Parsing failed") != std::string::npos || (l.rfind("In file included from cell:", 0) == 0)) continue; r += l + "\n"; } return r;
}
static cells::State g_state; static bool g_show;
static int process_cell(const char* code) {
    auto emit = [](const std::string& e) { auto t = tidy(e); if (!t.empty()) { fwrite(t.data(), 1, t.size(), stderr); fflush(stderr); } };
    std::vector<cells::Chunk> cs; std::string err;
    if (!cells::split(code, cs)) { emit(cells::g_why.empty() ? "error: this cell could not be understood\n" : cells::g_why); return 1; }
    if (cs.empty()) return 0;
    if (!g_show && !cs.back().semi && cs.back().kind == cells::Stmt && !cs.back().control) { std::string e; g_show = !run_again("#include \"" + helper_dir() + "show.hpp\"", e); if (!g_show) debug("show.hpp: " + e); }
    std::string first; int rc = 1; bool redef = false, reinit = false, updated = false;
    // Try: normal; new level for everything; and the same without recompiling dependent code from other cells.
    for (int attempt = 0; attempt < 4; ++attempt) {
        const bool force = attempt & 1, deps = attempt < 2;
        if (attempt == 1 && !redef && !reinit) continue; if (attempt >= 2 && !updated) break; if (attempt == 3 && !redef && !reinit) break;
        cells::Plan p; cells::plan(cs, g_state, force, p, deps); updated |= !p.updated.empty(); bool ran = false; rc = 0; err.clear(); std::string all;
        for (auto& step : p.steps) {
            err.clear();
            try { rc = run_again(step.code, err); } catch (...) { g_state = step.after; emit(all + err); throw; }     // it compiled, so its definitions exist
            if (rc) break; all += err; if (step.runs) { ran = true; g_state = step.after; }
        }
        if (rc == 0) { if (!p.steps.empty()) g_state = p.steps.back().after; if (updated && !deps) std::cerr << "note: code in earlier cells no longer compiles with this change and still uses the old version; update those cells\n" << std::flush; return rc; }
        bool rd = err.find("redefinition") != std::string::npos || err.find("only in their return type") != std::string::npos || err.find("uplicate definition") != std::string::npos;
        if (attempt == 0 || !rd) if (first.empty() || err.find("earlier cell") == std::string::npos) first = err;
        redef |= rd; reinit |= p.reinit; if (ran || (!rd && err.find("Failed to execute") != std::string::npos)) break;     // never run statements twice
    }
    // An error inside a template instantiation surfaces after the cell's statements were accepted, and clang-repl
    // would run them together with the next cell. Drain them now, silently.
    if (first.find("in instantiation of") != std::string::npos) {
        std::string e; auto* buf = std::cout.rdbuf(nullptr); try { run("static_assert(true);", e); } catch (...) {} std::cout.rdbuf(buf); std::cout.clear();
    }
    emit(first); return rc;
}
// Completion: clang-repl completes members ("v.pu") only inside a function body, and does not see names in our namespaces.
// Members of standard library types: compile (but never run) a function returning the object, then reflect on its type.
static void members(std::vector<std::string>& out, const std::string& before, const std::string& open, const std::string& object, const std::string& prefix) {
    using P = void*; if (!api.GetNamed || !api.GetRet || !api.GetPointee || !api.GetScope || !api.GetMethods || !api.GetName || !api.IsPublic || !api.NumBases || !api.Base || !api.GetFields || !api.IsPublicVar) return;
    std::string id = "__xcpp_probe" + std::to_string(++cells::State::next_id), err, tail; for (auto it = open.rbegin(); it != open.rend(); ++it) if (*it == '}') { tail += '}'; } if (!tail.empty()) tail.pop_back();
    // Unclosed inner blocks are fine: return from inside them.
    try { if (run_again("inline auto " + id + "() { " + before + " return ::__xcpp::ptr(" + object + "); " + tail + "}", err)) { debug("probe failed: " + err); return; } } catch (const std::exception& e) { debug(std::string("probe threw: ") + e.what()); return; }
    P f = api.GetNamed(id, nullptr); P ty = f ? api.GetRet(f) : nullptr; P pt = ty ? api.GetPointee(ty) : nullptr; std::vector<P> todo; if (P s = pt ? api.GetScope(pt) : nullptr) todo.push_back(s);
    debug("probe type " + std::to_string(!!f) + std::to_string(!!ty) + std::to_string(!!pt) + std::to_string(todo.size()));
    for (size_t i = 0; i < todo.size() && i < 32; ++i) {
        std::vector<P> ms; api.GetMethods(todo[i], ms); for (P m : ms) { auto n = api.GetName(m); if (api.IsPublic(m) && !n.empty() && n[0] != '_' && n[0] != '~' && n.rfind("operator", 0) && n.rfind(prefix, 0) == 0 && std::find(out.begin(), out.end(), n) == out.end() && n != api.GetName(todo[i])) out.push_back(n); }
        ms.clear(); api.GetFields(todo[i], ms); for (P m : ms) { auto n = api.GetName(m); if (api.IsPublicVar(m) && !n.empty() && n[0] != '_' && n.rfind(prefix, 0) == 0) out.push_back(n); }
        for (size_t k = 0, nb = api.NumBases(todo[i]); k < nb; ++k) if (P bs = api.Base(todo[i], k)) todo.push_back(bs);
    }
}
static void complete_cell(std::vector<std::string>& out, const char* code, unsigned line, unsigned col) {
    std::string c = code; size_t pos = 0;        // xeus-cpp passes line 1 and an offset into the whole cell
    size_t cur = std::min(c.size(), pos + (col ? col - 1 : 0)), b = cur; while (b && cells::idc(c[b - 1])) --b; bool member = b && (c[b - 1] == '.' || (b > 1 && c[b - 1] == '>' && c[b - 2] == '-') || (b > 1 && c[b - 1] == ':' && c[b - 2] == ':'));
    std::vector<cells::Tok> t; std::vector<std::pair<size_t, size_t>> d; std::string pre = c.substr(0, cur), use;
    if (!member) {
        api.Complete(out, code, line, col); auto pf = c.substr(b, cur - b);
        for (auto& [n, w] : g_state.where) if (n.find_first_of("(:") == n.npos && n.rfind(pf, 0) == 0 && !cells::is_op(n) && std::find(out.begin(), out.end(), n) == out.end()) out.push_back(n);
        std::erase_if(out, [](const std::string& s) { return s.rfind("__xcpp", 0) == 0; }); return;
    }
    // Keep the current statement only, plus any declarations typed before it in the same cell.
    std::string imp; if (cells::lex(pre, t, d)) for (auto& x : t) { auto w = g_state.where.find(x.s); if (x.k == 'i' && w != g_state.where.end() && !w->second.empty() && !g_state.spaces.count(x.s) && imp.find("::" + x.s + ";") == imp.npos) imp += "using ::" + w->second + "::" + x.s + "; "; }
    // clang-repl completes "p->x" but not "v.x": rewrite the object expression before the final dot.
    std::string object, before; size_t di = t.size(); if (!t.empty()) { if (t.back().s == ".") di = t.size() - 1; else if (t.size() > 1 && t[t.size() - 2].s == ".") di = t.size() - 2; }
    bool arrow = false; if (di == t.size() && !t.empty()) { if (t.back().s == "->") { di = t.size() - 1; arrow = true; } else if (t.size() > 1 && t[t.size() - 2].s == "->") { di = t.size() - 2; arrow = true; } }
    if (di < t.size() && di) {
        size_t e = di; while (e) {      // walk back over one postfix expression
            auto& x = t[e - 1]; if (x.k == 'p' && (x.s == ")" || x.s == "]" || x.s == "}")) { int n = 0; size_t q = e; while (q) { auto& y = t[--q].s; if (t[q].k != 'p') continue; if (y == ")" || y == "]" || y == "}") ++n; else if ((y == "(" || y == "[" || y == "{") && !--n) break; } e = q; if (e && (t[e - 1].k == 'i' || t[e - 1].s == ")" || t[e - 1].s == "]")) continue; }
            else if (x.k == 'i' || x.k == 's') --e; else break;
            if (e && cells::in(t[e - 1].s, { ".", "->", "::" })) { --e; continue; } break;
        }
        if (e < di) { for (size_t q = e; q < di; ++q) { object += t[q].s; if (q + 1 < di && t[q].k == 'i' && t[q + 1].k == 'i') object += " "; }
            for (size_t q = 0; q < e; ++q) if (t[q].k != '#') { before += t[q].s; before += " "; } if (arrow) object = "*(" + object + ")"; else { t[di].s = "); __xcpp_q->"; t[e].s = "auto* __xcpp_q = &(" + t[e].s; } }
    }
    // One line without comments and directives: completion positions are only reliable on line 1.
    std::string body; if (!t.empty()) for (auto& x : t) if (x.k != '#') { body += x.s; if (x.e != cur) body += x.e < pre.size() && isspace((unsigned char)pre[x.e]) ? " " : ""; }
    if (t.empty()) return;
    std::string open; for (auto& x : t) if (x.k == 'p') { if (x.s == "{") open += '}'; else if (x.s == "(") open += ')'; else if (x.s == "[") open += ']'; else if ((x.s == ")" || x.s == "]" || x.s == "}") && !open.empty()) open.pop_back(); }
    auto attempt = [&](const std::string& tx) { auto full = "void __xcpp_complete() { " + imp + tx; api.Complete(out, full.c_str(), 1, (unsigned)full.size() + 1);
    };
    // Inside a function body, complete against that body only (functions cannot be nested).
    size_t start = 0, bal = 0; for (size_t q = 0; q < body.size(); ++q) { if (body[q] == '{') { if (!bal++ && open.size()) start = q + 1; } else if (body[q] == '}' && bal) { if (!--bal) start = q + 1; } }
    if (object.empty() || imp.empty()) attempt(body.substr(start));      // for redefined types it can find the old one
    if (out.empty() && !object.empty()) {
        size_t st = 0, bl = 0; for (size_t q = 0; q < before.size(); ++q) { if (before[q] == '{') { if (!bl++ && open.size()) st = q + 1; } else if (before[q] == '}' && bl) { if (!--bl) st = q + 1; } }
        members(out, imp + before.substr(st), open, object, c.substr(b, cur - b));
    }
    std::erase_if(out, [](const std::string& s) { return s.find("__xcpp") != s.npos; });
}
