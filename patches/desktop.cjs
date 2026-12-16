// The Windows build already sets app.name and its profile path.
{
  const { app } = require('electron');
  app.setDesktopName('moko.desktop');
  app.on('browser-window-created', (_, window) => {
    window.setIcon(require('node:path').join(process.resourcesPath, 'moko.png'));
  });
}
