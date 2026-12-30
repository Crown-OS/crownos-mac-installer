# Install CrownOS beside macOS on an Intel Mac

The Intel app prepares the Mac and a USB drive. The CrownOS installer on the USB drive then installs CrownOS in the free space. macOS stays on the Mac.

**Status:** no Intel Mac model is qualified yet. The app installs nothing until the signed catalog has a stable entry for the exact model.

## Which Macs

- Intel Macs with macOS 12 or later, no T2 chip, and a model that the signed catalog lists.
- Macs with an Apple T2 chip are refused, also when Startup Security is off. The list of qualified T2 models (`MacHardware.qualifiedT2Models`) is empty. Add a model only with its physical qualification report.
- If macOS does not say clearly if the Mac has a T2 chip, the app stops.
- Apple silicon Macs are refused, also through Rosetta. Use the Apple silicon package.

## Before you start

1. Back up the Mac.
2. Connect the power adapter.
3. Get a USB drive that is larger than the image. All data on it will be lost.

## Steps

1. **Check.** The app checks the Mac model, the disk and the signed catalog.
2. **Download.** The app downloads the image and checks its size and SHA-256. A stopped download continues later.
3. **USB drive.** Choose the drive. The app shows only physical, writable USB drives. macOS asks for a password. The app writes the image, reads it back and compares it.
4. **Space.** Choose the space for CrownOS, from 32 GiB. The app uses space that is already free first. It then shows the old and the new size of macOS. After you accept, macOS checks the volume and makes its APFS container smaller. At least 20 GiB more than the minimum of macOS stays in macOS.
5. **Restart.** Shut down the Mac. Hold Option (⌥) and press the power button. Choose **EFI Boot**. In the CrownOS installer choose the free space. Do not choose **Erase disk**.

## What the app does not change

The app creates no partition and deletes none. It does not change the EFI partition, the startup disk or Startup Security. It stops for a Fusion Drive, a disk without a GUID partition map, a Windows partition or an unknown partition, and while FileVault encrypts or decrypts the disk.

## Give the space back to macOS

If you did not install CrownOS, find the APFS physical store with `diskutil list internal`, then run:

```sh
sudo diskutil apfs resizeContainer disk0s2 0
```

Replace `disk0s2` with the physical store of your Mac. `0` means all free space directly after the container.

## Engine mode

A front end can run the same steps. Each line on the standard output is one JSON object with `event` (`progress`, `result` or `error`) and `value`. The exit status is 0 on success.

| Command after `--engine` | Result |
| --- | --- |
| `inspect` | The hardware and the possible space |
| `plan --bytes N` | The new disk layout and its `digest` |
| `shrink --bytes N --accept DIGEST` | Makes exactly the plan with this digest |
| `release` | The verified catalog entry |
| `download` | The path of the verified image |
| `drives` | The USB drives, each with a `digest` |
| `write --accept DIGEST` | Writes and checks the drive with this digest |

Show the plan or the drive to the person and get an answer before you send its digest. Each command checks the Mac again. If the disk or the drive changed, the digest is not valid any more and nothing is changed. macOS shows its own password question for `shrink` and `write`.
