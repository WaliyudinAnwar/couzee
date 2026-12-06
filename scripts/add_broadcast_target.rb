# Menambahkan target ekstensi siaran "CouzeeBroadcast" ke Runner.xcodeproj.
# Dijalankan sekali; aman dijalankan ulang (berhenti jika sudah ada).
require 'xcodeproj'

project_path = File.expand_path('../ios/Runner.xcodeproj', __dir__)
project = Xcodeproj::Project.open(project_path)

if project.targets.any? { |t| t.name == 'CouzeeBroadcast' }
  puts 'CouzeeBroadcast sudah ada'
  exit 0
end

app = project.targets.find { |t| t.name == 'Runner' }
ext = project.new_target(:app_extension, 'CouzeeBroadcast', :ios, '15.0', nil, :swift)

group = project.main_group.new_group('CouzeeBroadcast', 'CouzeeBroadcast')
source = group.new_file('SampleHandler.swift')
group.new_file('Info.plist')
group.new_file('CouzeeBroadcast.entitlements')
ext.add_file_references([source])
ext.add_system_framework('ReplayKit')

ext.build_configurations.each do |config|
  s = config.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = 'id.couzee.couzee.broadcast'
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['INFOPLIST_FILE'] = 'CouzeeBroadcast/Info.plist'
  s['CODE_SIGN_ENTITLEMENTS'] = 'CouzeeBroadcast/CouzeeBroadcast.entitlements'
  s['SWIFT_VERSION'] = '5.0'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
  s['TARGETED_DEVICE_FAMILY'] = '1,2'
  s['SKIP_INSTALL'] = 'YES'
  s['APPLICATION_EXTENSION_API_ONLY'] = 'YES'
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  s['FLUTTER_BUILD_NAME'] = '1.0.0'
  s['FLUTTER_BUILD_NUMBER'] = '1'
end

app.build_configurations.each do |config|
  config.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
end
runner_group = project.main_group.children.find { |g| g.respond_to?(:path) && g.path == 'Runner' }
runner_group&.new_file('Runner.entitlements')

# Sematkan ekstensi ke dalam aplikasi (Embed App Extensions / PlugIns).
app.add_dependency(ext)
embed = app.new_copy_files_build_phase('Embed Foundation Extensions')
embed.dst_subfolder_spec = '13' # PlugIns
build_file = embed.add_file_reference(ext.product_reference, true)
build_file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }

# Fase "Thin Binary" Flutter harus berjalan setelah ekstensi disalin,
# jika tidak Xcode melaporkan siklus ketergantungan.
phases = app.build_phases
thin = phases.find { |p| p.respond_to?(:name) && p.name == 'Thin Binary' }
if thin
  phases.delete(embed)
  phases.insert(phases.index(thin), embed)
end

project.save
puts 'CouzeeBroadcast ditambahkan'
