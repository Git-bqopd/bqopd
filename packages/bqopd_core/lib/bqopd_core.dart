/// master export for the shared core package.
library bqopd_core;

// Config
export 'src/config/reader_tools_config.dart';
export 'src/config/page_template_registry.dart';
export 'src/config/kenney_asset_catalog.dart';
export 'src/config/kenney_2d_tile_data_uris.dart';

// Models
export 'src/models/article.dart';
export 'src/models/auth_user.dart';
export 'src/models/comment_markup.dart';
export 'src/models/fanzine.dart';
export 'src/models/fanzine_page.dart';
export 'src/models/folio_manuscript.dart';
export 'src/models/page_event.dart';
export 'src/models/page_template_models.dart';
export 'src/models/reader_tool.dart';
export 'src/models/panel_context.dart';
export 'src/models/game_models.dart';
export 'src/models/characterbook_models.dart';
export 'src/models/static_page.dart';
export 'src/models/user_account.dart';
export 'src/models/user_profile.dart';
export 'src/models/page_display_list.dart';
export 'src/models/publisher_models.dart';

// Game & Single-World Engine
export 'src/game/moo_object_system.dart';
export 'src/game/city_grid_map.dart';
export 'src/game/who_formatter.dart';
export 'src/game/terminal_world_engine.dart';
export 'src/game/terminal_admin_engine.dart';
export 'src/game/characterbook_builder.dart';
export 'src/game/kenney_glb_synthesizer.dart';

// Layout & Typography
export 'src/layout/font_metrics.dart';
export 'src/layout/publisher_layout_engine.dart';
export 'src/layout/fanzine_blueprint_engine.dart';

// Interfaces (Required for lookup in main.dart and UI)
export 'src/interfaces/auth_repository_interface.dart';
export 'src/interfaces/user_repository_interface.dart';
export 'src/interfaces/fanzine_repository_interface.dart';
export 'src/interfaces/engagement_repository_interface.dart';
export 'src/interfaces/upload_repository_interface.dart';
export 'src/interfaces/pipeline_repository_interface.dart';
export 'src/interfaces/i_engagement_service.dart';
export 'src/interfaces/i_event_service.dart';
export 'src/interfaces/i_game_service.dart';
export 'src/interfaces/i_view_service.dart';

// Utils
export 'src/utils/con_week.dart';
export 'src/utils/handle_validator.dart';
export 'src/utils/html_sanitizer.dart';
export 'src/utils/image_upload_validator.dart';
export 'src/utils/shortcode_generator.dart';
export 'src/utils/text_html_renderer.dart';

// Blocs
export 'src/blocs/auth/auth_bloc.dart';
export 'src/blocs/fanzine_editor_bloc.dart';
export 'src/blocs/interaction/interaction_bloc.dart';
export 'src/blocs/profile/profile_bloc.dart';
export 'src/blocs/upload/upload_bloc.dart';
