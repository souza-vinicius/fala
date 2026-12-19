#import "ports/field.hpp"

#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#import <Foundation/Foundation.h>

#include <unistd.h>

#include <algorithm>
#include <string>
#include <unordered_map>
#include <unordered_set>

extern "C" void fala_log_line(const char* line);

namespace fala {
namespace {

// O log do campo diz o papel do elemento, o app e o motivo de cada falha, nunca o texto.
void note(const std::string& line) { fala_log_line(("Fala! campo: " + line).c_str()); }

std::string bundle_of(pid_t pid) {
  NSRunningApplication* app = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
  NSString* name = app.bundleIdentifier ?: app.localizedName;
  return name != nil && name.UTF8String != nullptr ? std::string(name.UTF8String) : std::string("?");
}

std::string role_of(AXUIElementRef element) {
  CFTypeRef role = nullptr;
  if (AXUIElementCopyAttributeValue(element, kAXRoleAttribute, &role) != kAXErrorSuccess || role == nullptr) {
    return "?";
  }
  std::string out = "?";
  if (CFGetTypeID(role) == CFStringGetTypeID()) {
    NSString* text = (__bridge NSString*)role;
    out = text.UTF8String != nullptr ? text.UTF8String : "?";
  }
  CFRelease(role);
  return out;
}

std::string place_of(AXUIElementRef element) {
  pid_t pid = 0;
  AXUIElementGetPid(element, &pid);
  return role_of(element) + " em " + bundle_of(pid);
}

// Apps em Electron, como o Codex, só montam a árvore de acessibilidade quando alguém pede, e montam
// depois de um tempo. Pedir só na hora da tomada chega tarde: no Codex o AXFocusedUIElement devolveu
// -25212 mesmo depois do pedido. O campo pede a árvore a cada app que vem para a frente, fora da linha
// principal, para ela estar pronta quando a tomada começar. Apps nativos recusam o atributo e nada muda.
dispatch_queue_t tree_queue() {
  static dispatch_queue_t queue = dispatch_queue_create("com.fala.Fala.arvore", DISPATCH_QUEUE_SERIAL);
  return queue;
}

// Só a fila da árvore toca nestes conjuntos.
std::unordered_set<pid_t>& tree_asked() {
  static std::unordered_set<pid_t> asked;
  return asked;
}

std::unordered_set<pid_t>& tree_refused() {
  static std::unordered_set<pid_t> refused;
  return refused;
}

void ask_tree(pid_t pid) {
  if (pid <= 0 || pid == getpid()) {
    return;
  }
  dispatch_async(tree_queue(), ^{
    AXUIElementRef app = AXUIElementCreateApplication(pid);
    if (app == nullptr) {
      return;
    }
    AXUIElementSetMessagingTimeout(app, 0.5f);
    const AXError error = AXUIElementSetAttributeValue(app, CFSTR("AXManualAccessibility"), kCFBooleanTrue);
    CFRelease(app);
    if (error == kAXErrorSuccess && tree_asked().insert(pid).second) {
      note("árvore pedida a " + bundle_of(pid));
    }
    // Apps nativos recusam com -25205 e não interessam ao log. Outro código diz por que um app em
    // Electron, como o Codex, não montou a árvore.
    if (error != kAXErrorSuccess && error != kAXErrorAttributeUnsupported && tree_refused().insert(pid).second) {
      note("árvore recusada por " + bundle_of(pid) + " (" + std::to_string(static_cast<int>(error)) + ")");
    }
  });
}

// O app focado vem do elemento do sistema. Quando essa leitura falha, o app da frente responde.
// No macOS 26 a leitura do sistema devolveu -25200 e -25204 com o TextEdit na frente, enquanto o
// próprio TextEdit devolvia o campo focado.
AXUIElementRef copy_focused_app() {
  AXUIElementRef system = AXUIElementCreateSystemWide();
  AXUIElementRef app = nullptr;
  const AXError error = AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute, (CFTypeRef*)&app);
  CFRelease(system);
  if (error == kAXErrorSuccess && app != nullptr) {
    return app;
  }
  if (app != nullptr) {
    CFRelease(app);
  }
  NSRunningApplication* front = NSWorkspace.sharedWorkspace.frontmostApplication;
  if (front == nil) {
    return nullptr;
  }
  return AXUIElementCreateApplication(front.processIdentifier);
}

// blind recebe o pid quando o app da frente é outro e não diz qual elemento está focado. O Codex, em
// Electron, devolveu -25212 mesmo depois do pedido da árvore. Sem a permissão de acessibilidade
// (kAXErrorAPIDisabled) o Cmd+V também não sairia, então blind fica zero.
AXUIElementRef copy_focused(std::string* why = nullptr, pid_t* blind = nullptr) {
  AXUIElementRef app = copy_focused_app();
  if (app == nullptr) {
    if (why != nullptr) {
      *why = "sem app focado";
    }
    return nullptr;
  }
  pid_t pid = 0;
  if (AXUIElementGetPid(app, &pid) != kAXErrorSuccess || pid == getpid()) {
    CFRelease(app);
    if (why != nullptr) {
      *why = pid == getpid() ? "o Fala! estava na frente" : "sem pid do app focado";
    }
    return nullptr;
  }
  AXUIElementRef element = nullptr;
  AXError error = AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute, (CFTypeRef*)&element);
  if (error != kAXErrorSuccess || element == nullptr) {
    // Rede de segurança para um app que veio para a frente antes do Fala! abrir: pede a árvore e lê de novo.
    // A árvore pode não estar pronta ainda, e então a próxima tomada no mesmo app já encontra o campo.
    if (element != nullptr) {
      CFRelease(element);
      element = nullptr;
    }
    AXUIElementSetAttributeValue(app, CFSTR("AXManualAccessibility"), kCFBooleanTrue);
    error = AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute, (CFTypeRef*)&element);
  }
  CFRelease(app);
  if (error != kAXErrorSuccess || element == nullptr) {
    if (element != nullptr) {
      CFRelease(element);
    }
    if (why != nullptr) {
      *why = "AXFocusedUIElement " + std::to_string(static_cast<int>(error)) + " em " + bundle_of(pid);
    }
    if (blind != nullptr && error != kAXErrorAPIDisabled) {
      *blind = pid;
    }
    return nullptr;
  }
  return element;
}

bool password_field(AXUIElementRef element) {
  CFTypeRef role = nullptr;
  CFTypeRef subrole = nullptr;
  AXUIElementCopyAttributeValue(element, kAXRoleAttribute, &role);
  AXUIElementCopyAttributeValue(element, kAXSubroleAttribute, &subrole);
  const bool secure = (role != nullptr && CFEqual(role, kAXSecureTextFieldSubrole)) ||
                      (subrole != nullptr && CFEqual(subrole, kAXSecureTextFieldSubrole));
  if (role != nullptr) {
    CFRelease(role);
  }
  if (subrole != nullptr) {
    CFRelease(subrole);
  }
  return secure;
}

std::optional<FieldRect> bounds_for(AXUIElementRef element, CFRange range) {
  AXValueRef range_value = AXValueCreate(kAXValueTypeCFRange, &range);
  if (range_value == nullptr) {
    return std::nullopt;
  }
  CFTypeRef raw = nullptr;
  const AXError error =
      AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute, range_value, &raw);
  CFRelease(range_value);
  if (error != kAXErrorSuccess || raw == nullptr) {
    if (raw != nullptr) {
      CFRelease(raw);
    }
    return std::nullopt;
  }
  CGRect ax{};
  const bool got = CFGetTypeID(raw) == AXValueGetTypeID() && AXValueGetValue((AXValueRef)raw, kAXValueTypeCGRect, &ax);
  CFRelease(raw);
  if (!got || ax.size.width <= 0 || ax.size.height <= 0) {
    return std::nullopt;
  }
  CGFloat primary_top = 0;
  BOOL found = NO;
  for (NSScreen* screen in NSScreen.screens) {
    if (NSMinX(screen.frame) == 0 && NSMinY(screen.frame) == 0) {
      primary_top = NSMaxY(screen.frame);
      found = YES;
      break;
    }
  }
  if (!found) {
    for (NSScreen* screen in NSScreen.screens) {
      primary_top = std::max(primary_top, NSMaxY(screen.frame));
    }
  }
  FieldRect rect;
  rect.x = ax.origin.x;
  rect.y = primary_top - ax.origin.y - ax.size.height;
  rect.width = ax.size.width;
  rect.height = ax.size.height;
  return rect;
}

NSString* piece_of(const PlainText& text) {
  return [[NSString alloc] initWithBytes:text.value().data() length:text.value().size() encoding:NSUTF8StringEncoding];
}

}  // namespace

struct AxField::Held {
  std::unordered_map<std::uint64_t, AXUIElementRef> elements;
  // Tomadas num app que não mostra o campo: o alvo é o app, e a cola sai às cegas.
  std::unordered_map<std::uint64_t, pid_t> apps;
  id activation = nil;
  ~Held() {
    if (activation != nil) {
      [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:activation];
    }
    for (auto& entry : elements) {
      if (entry.second != nullptr) {
        CFRelease(entry.second);
      }
    }
  }
};

AxField::AxField() : held_(std::make_unique<Held>()) {
  NSRunningApplication* front = NSWorkspace.sharedWorkspace.frontmostApplication;
  if (front != nil) {
    ask_tree(front.processIdentifier);
  }
  held_->activation = [NSWorkspace.sharedWorkspace.notificationCenter
      addObserverForName:NSWorkspaceDidActivateApplicationNotification
                  object:nil
                   queue:nil
              usingBlock:^(NSNotification* event) {
                NSRunningApplication* app = event.userInfo[NSWorkspaceApplicationKey];
                if (app != nil) {
                  ask_tree(app.processIdentifier);
                }
              }];
}

AxField::~AxField() = default;

Capture AxField::capture() {
  std::string why;
  pid_t blind = 0;
  AXUIElementRef element = copy_focused(&why, &blind);
  if (element == nullptr) {
    // O app da frente não mostra o campo. O Fala! cola às cegas, como o Wispr Flow, e não confirma a
    // entrada. Com o Secure Input ligado pode haver um campo de senha, então a tomada termina guardada.
    if (blind > 0 && !IsSecureEventInputEnabled()) {
      note("campo invisível no começo da tomada (" + why + "), empréstimo às cegas");
      const FieldToken token{next_++};
      held_->apps[token.value] = blind;
      return Aim{AimField{token, ReadBack::impossible}};
    }
    note("nenhum no começo da tomada (" + why + (blind > 0 ? ", Secure Input ligado" : "") + ")");
    return Aim{AimNone{}};
  }
  if (password_field(element)) {
    CFRelease(element);
    note("senha no começo da tomada");
    return CapturePassword{};
  }
  Boolean settable = false;
  const bool can_read = AXUIElementIsAttributeSettable(element, kAXValueAttribute, &settable) == kAXErrorSuccess &&
                        settable;
  note(place_of(element) + (can_read ? ", escrita direta" : ", empréstimo"));
  const FieldToken token{next_++};
  held_->elements[token.value] = element;
  return Aim{AimField{token, can_read ? ReadBack::possible : ReadBack::impossible}};
}

Still AxField::still(FieldToken token) {
  auto app = held_->apps.find(token.value);
  if (app != held_->apps.end()) {
    // Às cegas, o alvo é o app: ele continua na frente, o Secure Input continua desligado, e o elemento
    // focado, se o app passou a mostrar um, não é senha.
    AXUIElementRef front = copy_focused_app();
    pid_t pid = 0;
    if (front != nullptr) {
      AXUIElementGetPid(front, &pid);
      CFRelease(front);
    }
    if (pid != app->second) {
      note("o app da frente mudou (agora " + (pid > 0 ? bundle_of(pid) : std::string("nenhum")) + ")");
      return Still::moved;
    }
    if (IsSecureEventInputEnabled()) {
      note("o Secure Input ligou durante a tomada");
      return Still::moved;
    }
    AXUIElementRef element = copy_focused();
    if (element != nullptr) {
      const bool secret = password_field(element);
      CFRelease(element);
      if (secret) {
        note("senha no fim da tomada");
        return Still::moved;
      }
    }
    return Still::here;
  }
  auto found = held_->elements.find(token.value);
  if (found == held_->elements.end() || found->second == nullptr) {
    note("o foco mudou (campo perdido)");
    return Still::moved;
  }
  std::string why;
  AXUIElementRef element = copy_focused(&why);
  if (element == nullptr) {
    note("o foco mudou (" + why + ")");
    return Still::moved;
  }
  const bool same = CFEqual(element, found->second);
  if (!same) {
    note("o foco mudou (agora " + place_of(element) + ")");
  }
  CFRelease(element);
  return same ? Still::here : Still::moved;
}

void AxField::prepare_insertion(FieldToken token, const PlainText& text) {
  inserted_.reset();
  pending_ = {};
  auto found = held_->elements.find(token.value);
  if (found == held_->elements.end() || found->second == nullptr) {
    return;
  }
  NSString* piece = piece_of(text);
  if (piece == nil || piece.length == 0) {
    return;
  }
  CFTypeRef range_ref = nullptr;
  if (AXUIElementCopyAttributeValue(found->second, kAXSelectedTextRangeAttribute, &range_ref) != kAXErrorSuccess ||
      range_ref == nullptr) {
    return;
  }
  CFRange range{};
  const bool got_range = AXValueGetValue((AXValueRef)range_ref, kAXValueTypeCFRange, &range);
  CFRelease(range_ref);
  if (!got_range || range.location < 0) {
    return;
  }
  pending_.token = token.value;
  pending_.location = range.location;
  pending_.length = static_cast<long>(piece.length);
  pending_.armed = true;
}

void AxField::finish_insertion(bool entered) {
  if (!entered || !pending_.armed) {
    inserted_.reset();
    pending_ = {};
    return;
  }
  auto found = held_->elements.find(pending_.token);
  const CFRange range{pending_.location, pending_.length};
  pending_ = {};
  if (found == held_->elements.end() || found->second == nullptr) {
    inserted_.reset();
    return;
  }
  inserted_ = bounds_for(found->second, range);
}

std::optional<FieldRect> AxField::inserted_bounds() const { return inserted_; }

WriteOutcome AxField::write_and_read_back(FieldToken token, const PlainText& text) {
  inserted_.reset();
  auto found = held_->elements.find(token.value);
  if (found == held_->elements.end() || found->second == nullptr) {
    note("escrita direta: campo perdido");
    return WriteOutcome::focus_moved;
  }
  AXUIElementRef element = found->second;
  AXUIElementRef focused = copy_focused();
  if (focused == nullptr || !CFEqual(focused, element)) {
    note(focused == nullptr ? "escrita direta: sem foco no fim" : "escrita direta: outro elemento no fim, " + place_of(focused));
    if (focused != nullptr) {
      CFRelease(focused);
    }
    return WriteOutcome::focus_moved;
  }
  CFRelease(focused);

  CFTypeRef raw = nullptr;
  if (AXUIElementCopyAttributeValue(element, kAXValueAttribute, &raw) != kAXErrorSuccess || raw == nullptr ||
      CFGetTypeID(raw) != CFStringGetTypeID()) {
    if (raw != nullptr) {
      CFRelease(raw);
    }
    note("escrita direta falhou: o valor do campo não é texto, " + place_of(element));
    return WriteOutcome::failed;
  }
  NSString* current = (__bridge_transfer NSString*)raw;

  CFTypeRef range_ref = nullptr;
  if (AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute, &range_ref) != kAXErrorSuccess ||
      range_ref == nullptr) {
    note("escrita direta falhou: sem seleção, " + place_of(element));
    return WriteOutcome::failed;
  }
  CFRange range{};
  const bool got_range = AXValueGetValue((AXValueRef)range_ref, kAXValueTypeCFRange, &range);
  CFRelease(range_ref);
  if (!got_range || range.location < 0 || range.length < 0 ||
      static_cast<NSUInteger>(range.location) > current.length ||
      static_cast<NSUInteger>(range.location) + static_cast<NSUInteger>(range.length) > current.length) {
    note("escrita direta falhou: seleção fora do texto, " + place_of(element));
    return WriteOutcome::failed;
  }

  NSString* piece = [[NSString alloc] initWithBytes:text.value().data()
                                             length:text.value().size()
                                           encoding:NSUTF8StringEncoding];
  if (piece == nil) {
    return WriteOutcome::failed;
  }
  NSMutableString* next = [current mutableCopy];
  [next insertString:piece atIndex:static_cast<NSUInteger>(range.location)];

  focused = copy_focused();
  if (focused == nullptr || !CFEqual(focused, element)) {
    if (focused != nullptr) {
      CFRelease(focused);
    }
    return WriteOutcome::focus_moved;
  }
  CFRelease(focused);

  const AXError set = AXUIElementSetAttributeValue(element, kAXValueAttribute, (__bridge CFStringRef)next);
  if (set != kAXErrorSuccess) {
    note("escrita direta falhou: o campo recusou o valor (" + std::to_string(static_cast<int>(set)) + "), " +
         place_of(element));
    return WriteOutcome::failed;
  }

  CFTypeRef after_raw = nullptr;
  if (AXUIElementCopyAttributeValue(element, kAXValueAttribute, &after_raw) != kAXErrorSuccess || after_raw == nullptr ||
      CFGetTypeID(after_raw) != CFStringGetTypeID()) {
    if (after_raw != nullptr) {
      CFRelease(after_raw);
    }
    return WriteOutcome::uncertain;
  }
  NSString* after = (__bridge_transfer NSString*)after_raw;
  if (![after isEqualToString:next]) {
    note("escrita direta incerta: o campo devolveu outro texto, " + place_of(element));
    return WriteOutcome::uncertain;
  }

  CFRange kept = range;
  kept.location = range.location + static_cast<CFIndex>(piece.length);
  AXValueRef kept_value = AXValueCreate(kAXValueTypeCFRange, &kept);
  if (kept_value != nullptr) {
    AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute, kept_value);
    CFRelease(kept_value);
  }

  CFTypeRef confirm_raw = nullptr;
  if (AXUIElementCopyAttributeValue(element, kAXValueAttribute, &confirm_raw) != kAXErrorSuccess ||
      confirm_raw == nullptr || CFGetTypeID(confirm_raw) != CFStringGetTypeID()) {
    if (confirm_raw != nullptr) {
      CFRelease(confirm_raw);
    }
    return WriteOutcome::uncertain;
  }
  NSString* confirm = (__bridge_transfer NSString*)confirm_raw;
  if (![confirm isEqualToString:next]) {
    return WriteOutcome::uncertain;
  }
  inserted_ = bounds_for(element, CFRange{range.location, static_cast<CFIndex>(piece.length)});
  note("escrita direta confirmada, " + place_of(element));
  return WriteOutcome::confirmed;
}

}  // namespace fala
