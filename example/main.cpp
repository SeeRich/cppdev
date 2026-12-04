#include <cstdint>
#include <limits>
#include <numeric>
#include <print>
#include <string_view>
#include <type_traits>

#if __cplusplus <= 202302L
#error "This example requires C++26 (-std=c++26)"
#endif

#if defined(__cpp_impl_reflection) && __has_include(<meta>)
#include <meta>
#define CPPDEV_HAS_REFLECTION 1
#else
#define CPPDEV_HAS_REFLECTION 0
#endif

namespace {

// C++26 P2741R3: user-generated static_assert messages
constexpr std::string_view kStaticAssertMsg =
    "C++26 user-generated static_assert message works";
static_assert(sizeof(std::uint64_t) == 8, kStaticAssertMsg);

// C++26 P2662R3: pack indexing
template <typename... Ts> using FirstType = Ts...[0];

template <typename... Ts> constexpr auto LastArg(Ts... args) {
  return args...[sizeof...(Ts) - 1];
}

static_assert(std::is_same_v<FirstType<int, double, char>, int>);
static_assert(LastArg(10, 20, 42) == 42);

// C++26 P2573R2: = delete("reason")
struct NonCopyable {
  int value{};
  explicit NonCopyable(int v) : value(v) {}
  NonCopyable(const NonCopyable &) = delete ("NonCopyable cannot be copied");
  NonCopyable &operator=(const NonCopyable &) =
      delete ("NonCopyable cannot be copy-assigned");
};

struct ServiceConfig {
  int port;
  bool tls;
  double timeout_sec;
};

#if CPPDEV_HAS_REFLECTION
template <typename T> void PrintReflectedStruct(const T &obj) {
  constexpr auto type_name = std::meta::identifier_of(^^T);
  std::println("  Reflected struct: {}", type_name);

  constexpr auto ctx = std::meta::access_context::current();
  template for (constexpr auto member : std::define_static_array(
                    std::meta::nonstatic_data_members_of(^^T, ctx))) {
    std::println("    .{} = {}", std::meta::identifier_of(member),
                 obj.[:member:]);
  }
}
#endif

constexpr std::string_view CompilerName() {
#if defined(__clang__)
  return "Clang";
#elif defined(__GNUC__)
  return "GCC";
#else
  return "Unknown";
#endif
}

} // namespace

int main() {
  std::println("=== cppdev C++26 Toolchain Smoke Test ({}) ===",
               CompilerName());
  std::println("  __cplusplus = {}", __cplusplus);

  // C++26 P2169R4: unnamed placeholder variables
  const NonCopyable guard_a{1};
  const NonCopyable guard_b{2};
  // cppcheck-suppress unreadVariable
  const auto _ = guard_a.value;
  // cppcheck-suppress unreadVariable
  const auto _ = guard_b.value;

  // C++26 P2662R3: pack indexing at runtime
  const auto last = LastArg(1, 2, 3, 99);
  std::println("  Pack indexing LastArg(1, 2, 3, 99) = {}", last);

  // C++26 P0543R3: saturating arithmetic
  const auto sat_sum = std::saturating_add<std::uint8_t>(250, 20);
  const auto sat_cast = std::saturating_cast<std::uint8_t>(-42);
  std::println("  std::saturating_add<uint8_t>(250, 20) = {}", sat_sum);
  std::println("  std::saturating_cast<uint8_t>(-42)    = {}", sat_cast);

  const ServiceConfig cfg{.port = 8443, .tls = true, .timeout_sec = 2.5};
#if CPPDEV_HAS_REFLECTION
  std::println("  C++26 reflection (<meta>, P2996): ENABLED");
  PrintReflectedStruct(cfg);
#else
  std::println(
      "  C++26 reflection (<meta>, P2996): not enabled on this compiler");
  std::println("  ServiceConfig{{.port={}, .tls={}, .timeout_sec={}}}",
               cfg.port, cfg.tls, cfg.timeout_sec);
#endif

  const bool ok = last == 99 &&
                  sat_sum == std::numeric_limits<std::uint8_t>::max() &&
                  sat_cast == 0 && cfg.port == 8443;
  return ok ? 0 : 1;
}
