/// The components that the desktop app and the web page of the hub share.
///
/// Wrap the app in an [MsTheme]: it gives the colours of the four looks, the
/// text styles and the pixel grid. Everything here is the look only: texts come
/// from outside, and nothing knows about servers or the protocol.
///
/// * Shape: [MsSurface] is the one stepped surface, [SteppedBorder] its
///   outline, [MsSlabColors] the colours of a state.
/// * Pressing: [MsPressable] and [MsStates], used by every control.
/// * Sizes are in dp of the design; [PixelScope] turns them into logical
///   pixels.
library;

export 'src/components/alert.dart';
export 'src/components/button.dart';
export 'src/components/change_bar.dart';
export 'src/components/chip.dart' hide MsDialogArea;
export 'src/components/choice.dart';
export 'src/components/console.dart';
export 'src/components/dialog.dart';
export 'src/components/empty_state.dart';
export 'src/components/field.dart' show MsFieldNotes;
export 'src/components/figures.dart';
export 'src/components/key.dart';
export 'src/components/list_row.dart' hide MsRowPlace;
export 'src/components/menu.dart' show MsMenu, MsMenuItem;
export 'src/components/nav_item.dart';
export 'src/components/page_head.dart';
export 'src/components/picture.dart';
export 'src/components/pressable.dart';
export 'src/components/progress.dart';
export 'src/components/segmented.dart';
export 'src/components/select.dart';
export 'src/components/setting_row.dart';
export 'src/components/slab.dart';
export 'src/components/slider.dart';
export 'src/components/steps.dart';
export 'src/components/switch.dart';
export 'src/components/tabs.dart';
export 'src/components/text.dart';
export 'src/components/text_input.dart';
export 'src/components/titlebar.dart';
export 'src/components/tooltip.dart';
export 'src/feedback/toast.dart';
export 'src/icons/icons.dart';
export 'src/layout/columns.dart';
export 'src/layout/equal_row.dart';
export 'src/layout/sectioned_page.dart';
export 'src/layout/split_row.dart';
export 'src/layout/stack.dart';
export 'src/layout/ticking.dart';
export 'src/shape/pixel_grid.dart';
export 'src/shape/spring.dart' show MsSprung, msSpring;
export 'src/shape/step_clock.dart';
export 'src/shape/stepped_border.dart';
export 'src/shape/surface.dart';
export 'src/theme.dart';
export 'src/tokens.g.dart';
