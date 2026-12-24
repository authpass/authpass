# Writes AutofillPrototype.xcodeproj. Run by build.sh.
#
# A project of its own on purpose: nothing here may reach macos/Runner.xcodeproj.

require 'xcodeproj'
require 'fileutils'

ROOT = __dir__
PATH = File.join(ROOT, 'AutofillPrototype.xcodeproj')
FileUtils.rm_rf(PATH)
project = Xcodeproj::Project.new(PATH)

host = project.new_target(:application, 'AuthPassAutofillPrototype', :osx, '14.0')
ext = project.new_target(:app_extension, 'Autofill', :osx, '14.0')

def sources(project, target, folder)
  group = project.main_group[folder] || project.new_group(folder, folder)
  Dir[File.join(ROOT, folder, '*.swift')].sort.each do |file|
    name = File.basename(file)
    ref = group.files.find { |f| f.path == name } || group.new_file(name)
    target.source_build_phase.add_file_reference(ref)
  end
end
sources(project, host, 'Shared')
sources(project, host, 'Host')
sources(project, ext, 'Shared')
sources(project, ext, 'Extension')

build = project.new_group('build', 'build')
flutter = build.new_file('flutter/FlutterMacOS.framework')
dart = build.new_file('flutter/App.framework')
[host, ext].each { |t| t.frameworks_build_phase.add_file_reference(flutter) }

def embed(target, name, folder, ref, attributes)
  phase = target.new_copy_files_build_phase(name)
  phase.symbol_dst_subfolder_spec = folder
  phase.add_file_reference(ref).settings = { 'ATTRIBUTES' => attributes }
end
# One Flutter engine in the app, shared by both (question 2). The Dart code
# belongs to the extension.
embed(host, 'Embed Flutter', :frameworks, flutter, %w[CodeSignOnCopy RemoveHeadersOnCopy])
embed(ext, 'Embed Dart', :frameworks, dart, %w[CodeSignOnCopy])
embed(host, 'Embed extension', :plug_ins, ext.product_reference, %w[RemoveHeadersOnCopy])
host.add_dependency(ext)

Dir[File.join(ROOT, 'build/vaults/*')].sort.each do |file|
  host.resources_build_phase.add_file_reference(build.new_file("vaults/#{File.basename(file)}"))
end

common = {
  'CODE_SIGN_STYLE' => 'Automatic',
  'CODE_SIGN_IDENTITY' => 'Apple Development',
  'DEVELOPMENT_TEAM' => '64ZPC769JY',
  'ENABLE_HARDENED_RUNTIME' => 'YES',
  # Off so the signature matches a release build: no get-task-allow.
  'CODE_SIGN_INJECT_BASE_ENTITLEMENTS' => 'NO',
  'FRAMEWORK_SEARCH_PATHS' => ['$(inherited)', '$(SRCROOT)/build/flutter'],
  'GENERATE_INFOPLIST_FILE' => 'YES',
  'MARKETING_VERSION' => '0.1',
  'CURRENT_PROJECT_VERSION' => '1',
  'SWIFT_VERSION' => '5.0',
  'ONLY_ACTIVE_ARCH' => 'NO',
}
host.build_configurations.each do |config|
  config.build_settings.merge!(common).merge!(
    'PRODUCT_BUNDLE_IDENTIFIER' => 'design.codeux.authpass.debug',
    'PRODUCT_NAME' => 'AuthPassAutofillPrototype',
    'INFOPLIST_KEY_CFBundleDisplayName' => 'AuthPass Prototype',
    'CODE_SIGN_ENTITLEMENTS' => 'Host/Host.entitlements',
    'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/../Frameworks']
  )
end
ext.build_configurations.each do |config|
  config.build_settings.merge!(common).merge!(
    'PRODUCT_BUNDLE_IDENTIFIER' => 'design.codeux.authpass.debug.autofill',
    'PRODUCT_NAME' => 'Autofill',
    'INFOPLIST_FILE' => 'Extension/Info.plist',
    'INFOPLIST_KEY_CFBundleDisplayName' => 'AuthPass Prototype',
    'CODE_SIGN_ENTITLEMENTS' => 'Extension/Extension.entitlements',
    'APPLICATION_EXTENSION_API_ONLY' => 'YES',
    'SKIP_INSTALL' => 'YES',
    'LD_RUNPATH_SEARCH_PATHS' => [
      '$(inherited)', '@executable_path/../../../../Frameworks'
    ]
  )
end

project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(host)
scheme.set_launch_target(host)
scheme.save_as(PATH, 'Prototype', true)
