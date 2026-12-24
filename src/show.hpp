#pragma once
// Displays the value of a cell's trailing expression.
#include <iostream>
#include <string>
#include <type_traits>
#include <typeinfo>
#include <utility>
namespace __xcpp {
template <class T> struct held { T&& v; };
template <class T> held<T> operator,(T&& v, tag) { return { static_cast<T&&>(v) }; }
template <class T> concept streams = requires(std::ostream& o, const T& v) { o << v; };
template <class T> concept ranged = requires(T& v) { v.begin() != v.end(); };
template <class T> concept pairish = requires(T& v) { v.first; v.second; };
template <class T> void print(T& v, bool top) {
    using D = std::remove_cvref_t<T>;
    if constexpr (std::is_same_v<D, bool>) std::cout << (v ? "true" : "false");
    else if constexpr (std::is_array_v<D> && !std::is_same_v<std::remove_cv_t<std::remove_extent_t<D>>, char>) { std::cout << "{ "; bool f = true; for (auto& x : v) { if (!f) std::cout << ", "; f = false; print(x, false); } std::cout << " }"; }
    else if constexpr (std::is_same_v<D, std::string> || std::is_same_v<D, char>) { const char* q = std::is_same_v<D, char> ? "'" : "\""; std::cout << q << v << q; }
    else if constexpr (streams<T>) std::cout << v;
    else if constexpr (ranged<T>) { std::cout << "{ "; bool f = true; for (auto&& x : v) { if (!f) std::cout << ", "; f = false; print(x, false); } std::cout << " }"; }
    else if constexpr (pairish<T>) { std::cout << "("; print(v.first, false); std::cout << ", "; print(v.second, false); std::cout << ")"; }
    else std::cout << "<" << typeid(D).name() << " object>";
}
template <class T> void show(held<T> h) { if constexpr (!std::is_base_of_v<std::ios_base, std::remove_cvref_t<T>>) { print(h.v, true); std::cout << std::endl; } }
inline void show(tag) {}
}
