# Adds the AuthPassAutofill credential provider extension to Runner.xcodeproj.
#
#   cd authpass/macos && BUNDLE_GEMFILE=../ios/Gemfile bundle exec ruby add_autofill_target.rb
#
# The macOS counterpart of ios/add_autofill_target.rb. Re-running replaces the
# target, so this is also how to change its settings or add a source file.
#
# Where it differs from iOS:
# - The extension carries its own Dart code. macOS allows a framework inside an
#   extension, and the sandbox keeps it from reading one inside the app.
# - App and extension share the app's FlutterMacOS.framework.
# - AUTHPASS_MAC_AUTOFILL decides whether the app contains the extension. See
#   Runner/Configs/Autofill.xcconfig, which also has the ids and the app group.

require 'xcodeproj'

TARGET_NAME = 'AuthPassAutofill'
# The passkey-ready API starts here. The app itself stays at 13.0.
DEPLOYMENT_TARGET = '14.0'
# The profile a release signs the extension with. See docs/autofill/macos.md.
EXTENSION_PROFILE = 'AuthPass macOS AutoFill AppStore'
EMBED_PHASE = 'Embed App Extensions'
# Compiled from the iOS extension, so both platforms run the same code.
SHARED_DIR = '../ios/AuthPassAutofill'
SHARED_SOURCES = %w[AutofillEngine.swift].freeze
# Compiled into the extension and into the app, which talk to each other.
CONNECTION_DIR = 'Shared'
# The app also compiles the iOS channel and shares the counters with the extension.
OUTCOMES = '../ios/Runner/AutofillOutcomes.swift'
APP_SOURCES = ['../ios/Runner/AutofillIdentityChannel.swift', OUTCOMES, 'Runner/PasskeyListener.swift'].freeze

project = Xcodeproj::Project.open('Runner.xcodeproj')
app = project.targets.find { |t| t.name == 'Runner' } or raise 'Runner target not found'

# --- start from scratch if we ran before --------------------------------------

project.targets.select { |t| t.name == TARGET_NAME }.each do |target|
  app.dependencies.select { |d| d.target == target }.each do |dependency|
    dependency.target_proxy&.remove_from_project
    dependency.remove_from_project
  end
  target.dependencies.to_a.each do |dependency|
    dependency.target_proxy&.remove_from_project
    dependency.remove_from_project
  end
  # Removing a target leaves its settings and its product behind.
  target.build_configurations.to_a.each(&:remove_from_project)
  target.build_configuration_list.remove_from_project
  target.product_reference&.remove_from_project
  target.remove_from_project
end
app.build_phases.select { |phase| phase.display_name == EMBED_PHASE }.each(&:remove_from_project)
project.main_group.children.select { |g| g.display_name == TARGET_NAME }.each do |group|
  group.recursive_children.each(&:remove_from_project)
  group.remove_from_project
end

# --- the target ----------------------------------------------------------------

target = project.new_target(:app_extension, TARGET_NAME, :osx, DEPLOYMENT_TARGET, nil, :swift)
# new_target links Cocoa through an SDK path of its own. Swift links by import.
target.frameworks_build_phase.files.to_a.each do |file|
  reference = file.file_ref
  target.frameworks_build_phase.remove_build_file(file)
  parent = reference.parent
  reference.remove_from_project
  parent.remove_from_project if parent.is_a?(Xcodeproj::Project::Object::PBXGroup) && parent.empty?
end

group = project.main_group.new_group(TARGET_NAME, TARGET_NAME)
sources = Dir.glob("#{TARGET_NAME}/*.swift").sort.map { |path| File.basename(path) }
raise 'no swift sources' if sources.empty?

sources.each { |name| target.add_file_references([group.new_reference(name)]) }
SHARED_SOURCES.each do |name|
  path = "#{SHARED_DIR}/#{name}"
  raise "missing #{path}" unless File.exist?(path)

  target.add_file_references([group.new_reference("../#{path}")])
end
%W[Info.plist #{TARGET_NAME}.entitlements embed_dart.sh].each { |name| group.new_reference(name) }

# macOS shows the icon of the extension, not of the app, next to a suggestion.
assets = app.resources_build_phase.files_references.find { |f| f.display_name == 'Assets.xcassets' }
raise 'Assets.xcassets not found' unless assets

target.add_resources([assets])

# Puts FlutterMacOS.framework where the extension is linked with it. Without
# this, a clean build only works if the app happens to get there first.
assemble = project.targets.find { |t| t.name == 'Flutter Assemble' }
raise 'Flutter Assemble not found' unless assemble

target.add_dependency(assemble)

dart = target.new_shell_script_build_phase('Embed Dart code')
dart.shell_path = '/bin/bash'
dart.shell_script = "bash \"$PROJECT_DIR/#{TARGET_NAME}/embed_dart.sh\"\n"
# Flutter decides itself what has to be built again.
dart.always_out_of_date = '1'

translations = target.new_shell_script_build_phase('Add translations')
translations.shell_path = '/bin/bash'
translations.shell_script = 'python3 "$PROJECT_DIR/../_tools/mac_autofill_texts.py" ' \
                            "\"$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH\"\n"
translations.always_out_of_date = '1'

# --- build settings --------------------------------------------------------------

# FLUTTER_ROOT, and the version and build number of the app.
generated = project.files.find { |f| f.path&.end_with?('ephemeral/Flutter-Generated.xcconfig') }
raise 'Flutter-Generated.xcconfig not found' unless generated

target.build_configurations.each do |config|
  config.base_configuration_reference = generated
  release = config.name == 'Release'
  config.build_settings = {
    'APPLICATION_EXTENSION_API_ONLY' => 'YES',
    'ASSETCATALOG_COMPILER_APPICON_NAME' => 'AppIcon',
    'CLANG_ENABLE_MODULES' => 'YES',
    'CODE_SIGN_ENTITLEMENTS' => "#{TARGET_NAME}/#{TARGET_NAME}.entitlements",
    # As for Runner: a release signs with stored profiles, see docs/apple-signing.md.
    'CODE_SIGN_IDENTITY' => release ? 'Apple Distribution' : 'Apple Development',
    'CODE_SIGN_STYLE' => release ? 'Manual' : 'Automatic',
    'PROVISIONING_PROFILE_SPECIFIER' => release ? EXTENSION_PROFILE : '',
    'DEVELOPMENT_TEAM' => '64ZPC769JY',
    'ENABLE_HARDENED_RUNTIME' => 'YES',
    'FRAMEWORK_SEARCH_PATHS' => ['$(inherited)', '$(PROJECT_DIR)/Flutter/ephemeral'],
    'INFOPLIST_FILE' => "#{TARGET_NAME}/Info.plist",
    # The engine is the app's. Our Dart code is loaded by path.
    'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/../../../../Frameworks'],
    'MACOSX_DEPLOYMENT_TARGET' => DEPLOYMENT_TARGET,
    'PRODUCT_BUNDLE_IDENTIFIER' => '$(AUTHPASS_APP_ID).autofill',
    'PRODUCT_NAME' => '$(TARGET_NAME)',
    'SKIP_INSTALL' => 'YES',
    'SWIFT_VERSION' => '5.0',
  }
  # Debug Dart code is compiled while it runs. Release code is not.
  config.build_settings['RUNTIME_EXCEPTION_ALLOW_JIT'] = 'YES' if config.name == 'Debug'
  # An app without the extension still compiles it, but needs no profile for it.
  config.build_settings['CODE_SIGNING_ALLOWED'] = '$(AUTHPASS_MAC_AUTOFILL)'
end

# --- the app's side of it ------------------------------------------------------------

connection = Dir.glob("#{CONNECTION_DIR}/*.swift").sort
raise 'no connection sources' if connection.empty?

runner = project.main_group.children.find { |g| g.display_name == 'Runner' }
connection.each do |path|
  target.add_file_references([group.new_reference("../#{path}")])
end
(APP_SOURCES + connection).each do |path|
  raise "missing #{path}" unless File.exist?(path)

  # Only what the app has, not the reference the extension just got.
  runner.files.select { |f| f.path && File.basename(f.path) == File.basename(path) }.each do |file|
    app.source_build_phase.remove_file_reference(file)
    file.remove_from_project
  end
  inside = path.delete_prefix('Runner/')
  reference = runner.new_reference(inside == path ? "../#{path}" : inside)
  app.source_build_phase.add_file_reference(reference)
  target.source_build_phase.add_file_reference(reference) if path == OUTCOMES
end

# --- embed into the app ------------------------------------------------------------

app.add_dependency(target)
embed = app.new_copy_files_build_phase(EMBED_PHASE)
embed.symbol_dst_subfolder_spec = :plug_ins
embed.add_file_reference(target.product_reference).settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
# Ahead of the scripts, where Xcode puts it. Flutter's declares the app as its
# output, and Xcode would call a later phase a dependency cycle.
app.build_phases.move(embed, app.build_phases.index(app.resources_build_phase) + 1)

app.build_configurations.each do |config|
  config.build_settings.merge!(
    'AUTHPASS_SKIPPED_EXTENSION_NO' => "#{TARGET_NAME}.appex",
    'EXCLUDED_SOURCE_FILE_NAMES' => '$(AUTHPASS_SKIPPED_EXTENSION_$(AUTHPASS_MAC_AUTOFILL))'
  )
end

project.save
puts "added #{TARGET_NAME} (macOS #{DEPLOYMENT_TARGET})"
