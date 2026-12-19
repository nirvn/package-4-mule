import QtQuick
import QtQuick.Controls

import org.qfield.core
import org.qfield.gui
import org.qgis

Item {
  id: plugin

  property var mainWindow: iface.mainWindow()

  property QFieldCloudConnection cloudConnection: iface.findItemByObjectName("cloudConnection")
  property QFieldCloudProjectsModel cloudProjectsModel: iface.findItemByObjectName("cloudProjectsModel")

  Component.onCompleted: {
    iface.addItemToPluginsToolbar(packagingButton)
  }
  
  QfToolButton {
    id: packagingButton
    iconSource: 'icon.svg'
    iconColor: cloudProjectsModel.currentProject && cloudProjectsModel.layerObserver.deltaFileWrapper.count > 0 ? QfTheme.cloudColor : QfTheme.toolButtonColor
    bgcolor: QfTheme.toolButtonBackgroundColor
    round: true
    visible: cloudProjectsModel.currentProject
    width: cloudProjectsModel.currentProject ? 48 : 0
    height: width
    
    onClicked: {
      if (checkPackageReadiness()) {
        packagingRequestDialog.open();
      }
    }
  }
  
  QfDialog {
    id: packagingRequestDialog
    parent: mainWindow.contentItem

    width: Math.min(mainWindow.width - 120, 400)

    title: qsTr("Package 4 mule")

    Label {
      width: parent.width
      font: QfTheme.defaultFont
      color: QfTheme.mainTextColor
      wrapMode: Text.WordWrap
      text: qsTr("You are about to trigger a package to deliver to a mule, proceed?")
    }

    onAccepted: {
      package4Mule();
    }
  }
  
  function checkPackageReadiness() {
    if (!cloudProjectsModel.currentProject) {
      mainWindow.displayToast(qsTr("The currently opened project is not a cloud project"), 'warning');
      return false;
    }
    
    const deltaFileWrapper = cloudProjectsModel.layerObserver.deltaFileWrapper;
    if (deltaFileWrapper.isPushing) {
      mainWindow.displayToast(qsTr("The cloud project is busy uploading already"), 'error');
      return false;
    }

    if (deltaFileWrapper.count === 0) {
      mainWindow.displayToast(qsTr("There are no local changes within the cloud project"));
      return false;
    }
    
    return true;
  }

  function package4Mule() {
    if (!checkPackageReadiness()) {
      return;
    }

    const deltaFileWrapper = cloudProjectsModel.layerObserver.deltaFileWrapper;
    const projectFolder = QfFileUtils.absolutePath(qgisProject.fileName);
    const timestamp = new Date().toISOString().replace(/[:.]/g, '-');
    let zipFilePath = QfFileUtils.nativeSeparatorsPath(projectFolder + '/mule_packages/mule_package-'+cloudConnection.username+'-'+timestamp+'.zip');
    deltaFileWrapper.isPushing = true;
    try {
      let filesToZip = [];
      const deltaFilePath = deltaFileWrapper.toFileForPush(QfFileUtils.nativeSeparatorsPath(projectFolder + '/mule_packages/tmp/deltafile.json'));
      if (deltaFilePath === "") {
        throw new Error("Delta file wrapper could not write file");
      }
      filesToZip.push(deltaFilePath);

      const attachmentFileNames = Object.keys(deltaFileWrapper.attachmentFileNames());
      for (const attachmentFileName of attachmentFileNames) {
        const attachmentFilePath = QfFileUtils.nativeSeparatorsPath(projectFolder + '/' + attachmentFileName);
        const destinationFilePath = QfFileUtils.nativeSeparatorsPath(projectFolder + '/mule_packages/tmp/attachments/' + attachmentFileName);
        console.log(attachmentFilePath);
        console.log(destinationFilePath);
        if (!QfFileUtils.copyFile(attachmentFilePath, destinationFilePath)) {
          console.log("Mule warning: attachment '" + attachmentFileName + "' could not be copied");
        }
        filesToZip.push(destinationFilePath);
      }

      const projectDetails = {
        "project_id": cloudProjectsModel.currentProject.id,
        "username": cloudConnection.username,
      };

      const projectDetailsPath = QfFileUtils.nativeSeparatorsPath(projectFolder + '/mule_packages/tmp/projectdetails.json');
      if (!QfFileUtils.writeFileContent(projectDetailsPath, JSON.stringify(projectDetails))) {
        throw new Error("Project details JSON could not be written");
      }
      filesToZip.push(projectDetailsPath)

      if (!QfFileUtils.safeZip(zipFilePath, filesToZip, QfFileUtils.nativeSeparatorsPath(projectFolder + '/mule_packages/tmp/'), true)) {
        zipFilePath = "";
        throw new Error("Zip file could not be created");
      }

      deltaFileWrapper.reset();
      deltaFileWrapper.resetId();
      deltaFileWrapper.toFile();
    } catch (error) {
      console.log("Mule error: " + error.message);
      mainWindow.displayToast(error.message, 'error');
    }
    deltaFileWrapper.isPushing = false;

    QfFileUtils.deleteDirectory(QfFileUtils.nativeSeparatorsPath(projectFolder + '/mule_packages/tmp/'))

    if (zipFilePath !== "") {
      platformUtilities.sendDatasetTo(zipFilePath);
    }
  }
}
