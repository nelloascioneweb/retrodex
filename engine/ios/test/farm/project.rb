# Makes the small Xcode project that runs FarmTests.swift, with the game of
# $GAME (a zip in base64) in it.
#   GAME=... ruby project.rb <empty folder>
require 'xcodeproj'

folder = ARGV.fetch(0)
File.write(File.join(folder, 'FarmTests.swift'),
           File.read(File.join(__dir__, 'FarmTests.swift')).sub('data:GAME') { "data:#{ENV.fetch('GAME')}" })
project = Xcodeproj::Project.new(File.join(folder, 'FarmTests.xcodeproj'))
target = project.new_target(:ui_test_bundle, 'FarmTests', :ios, '16.4', nil, :swift)
target.add_file_references([project.new_file('FarmTests.swift')])
target.build_configurations.each do |c|
  c.build_settings.merge!(
    'PRODUCT_BUNDLE_IDENTIFIER' => 'io.github.nelloascioneweb.retrodex.farmtests',
    'GENERATE_INFOPLIST_FILE' => 'YES',
    'SWIFT_VERSION' => '5.0',
    'TARGETED_DEVICE_FAMILY' => '1,2',
    'CODE_SIGNING_ALLOWED' => 'NO',
  )
end
project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_test_target(target)
scheme.save_as(project.path, 'FarmTests')
