#!/usr/bin/env ruby
# Regenerates only the app project and shared scheme. It never signs, installs or uploads an app.
require 'pathname'
require 'xcodeproj'

ROOT = Pathname.new(__dir__).parent.expand_path.freeze
APP = ROOT.join('PocketPeek').freeze
PROJECT_PATH = ROOT.join('PocketPeek.xcodeproj').freeze
DEFAULT_API = 'https://budgetwis3.vercel.app/api/v1/'.freeze
ORT_VERSION = '1.24.2'.freeze

abort 'Install xcodeproj 1.28.1: gem install --user-install xcodeproj -v 1.28.1' unless Xcodeproj::VERSION == '1.28.1'
abort "Missing app directory: #{APP}" unless APP.directory?

project = Xcodeproj::Project.new(PROJECT_PATH.to_s, false, 60)
project.root_object.attributes['LastUpgradeCheck'] = '1600'
project.root_object.development_region = 'en'
project.root_object.known_regions = %w[en my Base]
project.build_configurations.each do |configuration|
  configuration.build_settings['BUDGETWISE_API_BASE_URL'] = DEFAULT_API
  configuration.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = 'app.budgetwise.ios'
  configuration.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '17.0'
end

target = project.new_target(:application, 'PocketPeek', :ios, '17.0')
target.build_configurations.each do |configuration|
  settings = configuration.build_settings
  settings['PRODUCT_NAME'] = 'PocketPeek'
  settings['SWIFT_VERSION'] = '5.0'
  settings['SWIFT_OBJC_BRIDGING_HEADER'] = 'PocketPeek/Voice/PocketPeekVoice-Bridging-Header.h'
  settings['CLANG_CXX_LANGUAGE_STANDARD'] = 'c++17'
  settings['CLANG_ENABLE_OBJC_ARC'] = 'YES'
  settings['CODE_SIGN_STYLE'] = 'Automatic'
  settings['GENERATE_INFOPLIST_FILE'] = 'NO'
  settings['INFOPLIST_FILE'] = 'PocketPeek/Info.plist'
  settings.delete('ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME')
  settings['ASSETCATALOG_COMPILER_APPICON_NAME'] = 'AppIcon'
  settings['TARGETED_DEVICE_FAMILY'] = '1,2'
  settings['SUPPORTS_MACCATALYST'] = 'NO'
  settings['ENABLE_USER_SCRIPT_SANDBOXING'] = 'YES'
  settings['MARKETING_VERSION'] = '0.1.0'
  settings['CURRENT_PROJECT_VERSION'] = '1'
  settings['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks']
end

app_group = project.main_group.new_group('PocketPeek', 'PocketPeek')
# Sorting and generated stable UUIDs make repeated runs byte-for-byte reproducible.
source_paths = APP.glob('**/*').select do |path|
  path.file? && %w[.swift .mm .m .h].include?(path.extname) && !path.each_filename.to_a.include?('tests')
end.sort
source_paths.each do |path|
  reference = app_group.new_file(path.relative_path_from(APP).to_s)
  target.source_build_phase.add_file_reference(reference, true) unless path.extname == '.h'
end
app_group.new_file('Info.plist')

resource_paths = APP.join('Resources').glob('*').select(&:exist?).sort
resource_paths += APP.join('Voice/Licenses').glob('*').select(&:file?).sort
resource_paths.each do |path|
  reference = app_group.new_file(path.relative_path_from(APP).to_s)
  target.resources_build_phase.add_file_reference(reference, true)
end

configuration_reference = project.main_group.new_file('Config/Default.xcconfig')
target.build_configurations.each { |configuration| configuration.base_configuration_reference = configuration_reference }

core = project.new(Xcodeproj::Project::Object::XCLocalSwiftPackageReference)
core.relative_path = '.'
project.root_object.package_references << core
dependency = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
dependency.package = core
dependency.product_name = 'PocketPeekCore'
target.package_product_dependencies << dependency
framework = project.new(Xcodeproj::Project::Object::PBXBuildFile)
framework.product_ref = dependency
target.frameworks_build_phase.files << framework

ort = project.frameworks_group.new_file(".native-dependencies/#{ORT_VERSION}/onnxruntime.xcframework", :project)
target.frameworks_build_phase.add_file_reference(ort, true)

project.predictabilize_uuids
project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(target)
scheme.set_launch_target(target)
prepare = Xcodeproj::XCScheme::ExecutionAction.new(nil, :shell_script)
content = Xcodeproj::XCScheme::ShellScriptActionContent.new
content.title = 'Prepare Microsoft ONNX Runtime'
content.script_text = '/usr/bin/python3 "$SRCROOT/scripts/prepare-onnxruntime.py"'
content.buildable_reference = Xcodeproj::XCScheme::BuildableReference.new(target)
prepare.action_content = content
scheme.build_action.add_pre_action(prepare)
scheme.launch_action.build_configuration = 'Debug'
scheme.profile_action.build_configuration = 'Release'
scheme.archive_action.build_configuration = 'Release'
scheme.save_as(PROJECT_PATH.to_s, 'PocketPeek', true)
puts "Generated #{PROJECT_PATH.relative_path_from(ROOT)} (#{source_paths.count { |path| path.extname != '.h' }} source files, #{resource_paths.length} resources)."
