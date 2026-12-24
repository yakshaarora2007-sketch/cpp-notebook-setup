#pragma once
// Included before the first cell of every C++ notebook.
//@LOAD@
namespace __xcpp {
inline char arg0[] = "cell"; inline char* argv[] = { arg0, nullptr };
struct tag {}; struct at { void* p; };
template <class T> __remove_reference_t(T)* ptr(T&&);     // completion only
template <class T, class U> inline constexpr bool same = false; template <class T> inline constexpr bool same<T, T> = true;
}
inline void* operator new(decltype(sizeof 0), __xcpp::at a) noexcept { return a.p; }
inline void operator delete(void*, __xcpp::at) noexcept {}
namespace __xcpp {
// Constraints, not static_assert: a mismatch must be a parse error so the caller can fall back.
template <class T, class U> requires (same<T, U> && __is_constructible(T, T&&)) void reinit(T& o, U& n) { o.~T(); ::new (at{ (void*)&o }) T(static_cast<T&&>(n)); }
template <class T, decltype(sizeof 0) N> requires (__is_constructible(__remove_all_extents(T), __remove_all_extents(T)&&) && !__is_const(__remove_all_extents(T))) void reinit(T (&o)[N], T (&n)[N]) { for (decltype(N) i = 0; i < N; ++i) reinit(o[i], n[i]); }
}
