# Makes the small Xcode project that runs AddGameTests.swift. It has no app of
# its own: it drives the Retrodex already installed on the simulator.
#   ruby project.rb <empty folder>
require 'xcodeproj'
require 'fileutils'

folder = ARGV.fetch(0)
FileUtils.cp(File.join(__dir__, 'AddGameTests.swift'), folder)
project = Xcodeproj::Project.new(File.join(folder, 'AddGameTests.xcodeproj'))
target = project.new_target(:ui_test_bundle, 'AddGameTests', :ios, '17.0', nil, :swift)
target.add_file_references([project.new_file('AddGameTests.swift')])
target.build_configurations.each do |c|
  c.build_settings.merge!(
    'PRODUCT_BUNDLE_IDENTIFIER' => 'io.github.nelloascioneweb.retrodex.addgametests',
    'GENERATE_INFOPLIST_FILE' => 'YES',
    'SWIFT_VERSION' => '5.0',
    'CODE_SIGNING_ALLOWED' => 'NO',
  )
end
project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_test_target(target)
scheme.save_as(project.path, 'AddGameTests')
