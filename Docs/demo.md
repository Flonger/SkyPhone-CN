<!-- Modified by the SkyPhone CN project for the public 113 release. -->
# First session and voice commands

Updated for SkyPhone CN from the upstream cell-use demo guide. Complete [setup](setup.md) first. For examples in Chinese, see the [113 guide](SkyPhone-113-ZH.md).

## Test with Calculator

1. Unlock your iPhone, close sensitive screens and hide private notification previews.
2. Start a session. Your screen and microphone are shared with OpenAI. Keep SkyPhone in the foreground until it is listening.
3. Ask the assistant to open Calculator and multiply 123 by 456. Check that the result is 56088. Stop the session when you finish.

## Optional local Mandarin commands

Before starting a new session, open **Settings → On-device speech** and enable **Local voice commands**. Local recognition requires support for on-device Mandarin speech and user authorization. Say one command at a time and pause for the result. Nearby speech or video audio can trigger a command.

| Spoken command | Effect |
| --- | --- |
| 点赞 / 取消点赞 | Check the current short-video feed and request the corresponding like state. |
| 下一条视频 / 上一条视频 | Attempt one swipe in the recognized video feed. |
| 停一下 / 停止操作 / 打断 | Interrupt outstanding actions. Sharing and listening continue. |
| 暂停会话 | Pause sharing, including microphone input. Resume manually. |
| 停止会话 | End the session. |

The app uses the visible screen for verification. A layout change, overlay or ambiguous result can stop an operation. An interruption cannot reverse an action already completed by another app. Use the on-screen stop control if speech recognition fails.

**Dynamic Island captions** is a separate setting. It shows selected command summaries and common short questions. Other speech receives a generic listening indicator. Anyone looking at the Lock Screen may see these previews.

## WeChat drafts

Try the [keyboard self-test](setup.md#enable-chinese-keyboard-sharing) first. For manual review, leave voice sending off. In a blank chat field, use the globe key to choose **SkyPhone 中文输入**. When the keyboard shows SKY and four digits, dictate a draft. Review the inserted text and send it yourself. The digits identify the current keyboard field. You do not need to read or enter them.

**Voice sending may send or recall messages without an additional tap.** It has a separate switch in **WeChat & Keyboard Input**. Anyone within earshot may trigger it. If you choose to test it, use WeChat's File Transfer Assistant first and avoid sensitive content.

- Say “帮我给文件传输助手发微信说蓝天白云”. Keep the phone in portrait orientation. Wait for a visible result before touching Send or repeating the command.
- For an unedited draft that this keyboard just inserted, say “撤销草稿” to clear it or “发送这条” to request sending. The draft must still be in the same field and session within the 60-second window. An interrupted cleanup can leave part of the text.
- For the most recent verified outgoing bubble, “撤回刚才那条” requests recall while the in-app verification is fresh and WeChat offers the action. A local time window of up to 75 seconds applies. A recipient may already have seen the message.

A visible message bubble cannot establish delivery. Check the chat before repeating any request.
