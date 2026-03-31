project('kairos', 'c')

vulkan_dep = dependency('vulkan')
glib_dep = dependency('glib-2.0')

shared_library('kairos', 'csrc/kairos.c',
  dependencies: [vulkan_dep, glib_dep],
  c_args: '-O')
