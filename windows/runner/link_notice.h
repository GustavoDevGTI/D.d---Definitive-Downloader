#ifndef RUNNER_LINK_NOTICE_H_
#define RUNNER_LINK_NOTICE_H_

#include <flutter/binary_messenger.h>

// Channel "br.com.definitivedownloader/notice": a Windows notification in the
// corner of the screen when Capturar links receives a copied link. A new
// link replaces the previous notice. The sound is the app's own chime.
void RegisterLinkNotice(flutter::BinaryMessenger* messenger);

#endif  // RUNNER_LINK_NOTICE_H_
