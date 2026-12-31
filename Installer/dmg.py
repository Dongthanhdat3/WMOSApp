import os
format = 'UDZO'
size = '64M'
installer = os.environ['SIXTWO_WRAPPER']
files = [installer]
icon = os.environ['SIXTWO_ICON']
background = os.environ['SIXTWO_BG']
icon_locations = {os.path.basename(installer): (418, 233)}
window_rect = ((165, 130), (836, 470))
default_view = 'icon-view'
show_status_bar = show_pathbar = show_toolbar = show_tab_view = show_sidebar = False
arrange_by = None
icon_size = 112
text_size = 10
