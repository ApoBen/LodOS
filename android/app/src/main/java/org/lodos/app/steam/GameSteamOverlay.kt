// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.steam

import android.content.Context
import android.graphics.BitmapFactory
import android.util.Log
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material.icons.outlined.Star
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.gamenative.R
import app.gamenative.service.SteamOverlayClient
import app.gamenative.ui.component.GameInviteOverlay
import app.gamenative.ui.component.SteamInviteState
import app.gamenative.ui.data.Achievement
import app.gamenative.ui.util.AchievementNotification
import app.gamenative.ui.util.AchievementNotificationManager
import app.gamenative.ui.util.GameInviteNotificationManager
import com.winlator.container.Container
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.lodos.steam.SteamLib

private const val TAG = "LodosSteamOverlay"

private val SteamBg = Color(0xFF1B2838)
private val SteamHeaderBg = Color(0xFF171A21)
private val SteamCardBg = Color(0xFF223042)
private val SteamCardAltBg = Color(0xFF243447)
private val SteamBlue = Color(0xFF1A9FFF)
private val SteamLightBlue = Color(0xFF66C0F4)
private val SteamGreen = Color(0xFF5C7E10)
private val SteamOnlineGreen = Color(0xFFA4D007)
private val SteamTextPrimary = Color(0xFFF3F4F6)
private val SteamTextSecondary = Color(0xFF8F98A0)

private object SteamImageCache {
    private val mem = ConcurrentHashMap<String, ImageBitmap>()

    suspend fun load(context: Context, url: String): ImageBitmap? {
        if (url.isBlank()) return null
        mem[url]?.let { return it }
        return withContext(Dispatchers.IO) {
            runCatching {
                val dir = File(context.cacheDir, "steam_overlay_img").apply { mkdirs() }
                val key = MessageDigest.getInstance("SHA-256")
                    .digest(url.toByteArray())
                    .joinToString("") { "%02x".format(it) }
                val file = File(dir, "$key.img")
                val bytes = if (file.isFile && file.length() > 0L) {
                    file.readBytes()
                } else {
                    val conn = (URL(url).openConnection() as HttpURLConnection).apply {
                        connectTimeout = 4000
                        readTimeout = 5000
                        instanceFollowRedirects = true
                    }
                    try {
                        if (conn.responseCode in 200..299) {
                            conn.inputStream.use { it.readBytes() }.also { data ->
                                if (data.isNotEmpty()) file.writeBytes(data)
                            }
                        } else {
                            null
                        }
                    } finally {
                        conn.disconnect()
                    }
                } ?: return@withContext null
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.asImageBitmap()?.also { bmp ->
                    mem[url] = bmp
                }
            }.getOrNull()
        }
    }
}

@Composable
private fun rememberSteamImage(url: String): ImageBitmap? {
    val ctx = LocalContext.current
    val state by produceState<ImageBitmap?>(initialValue = null, key1 = url) {
        value = SteamImageCache.load(ctx, url)
    }
    return state
}

@Composable
fun GameSteamOverlayHost(
    steamAppId: Int,
    gameName: String,
    container: Container?,
    overlayOpen: Boolean,
    initialTab: Int,
    onClose: () -> Unit,
    onConnectJoin: (targetAppId: Int, connectString: String, lobbyId: Long) -> Unit,
) {
    Box(modifier = Modifier.fillMaxSize()) {
        // Vendored GameNative incoming-invite toast (unchanged).
        GameInviteOverlay()
        // Real-time achievement unlock toast fed by AchievementWatcher.
        LodosAchievementToast()

        AnimatedVisibility(
            visible = overlayOpen,
            enter = fadeIn(),
            exit = fadeOut(),
        ) {
            SteamShiftTabOverlay(
                steamAppId = steamAppId,
                gameName = gameName,
                container = container,
                initialTab = initialTab,
                onClose = onClose,
                onConnectJoin = onConnectJoin,
            )
        }
    }
}

@Composable
private fun BoxScope.LodosAchievementToast() {
    var current by remember { mutableStateOf<AchievementNotification?>(null) }
    var visible by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        AchievementNotificationManager.notifications.collect { notification ->
            current = notification
            visible = true
            delay(4000)
            visible = false
            delay(300)
            current = null
        }
    }

    AnimatedVisibility(
        visible = visible && current != null,
        modifier = Modifier
            .align(Alignment.BottomEnd)
            .padding(16.dp),
        enter = fadeIn(),
        exit = fadeOut(),
    ) {
        val item = current ?: return@AnimatedVisibility
        val iconBmp = rememberSteamImage(item.iconUrl.orEmpty())
        Surface(
            shape = RoundedCornerShape(10.dp),
            color = SteamHeaderBg,
            border = BorderStroke(1.dp, SteamLightBlue.copy(alpha = 0.35f)),
            shadowElevation = 8.dp,
        ) {
            Row(
                modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (iconBmp != null) {
                    Image(
                        bitmap = iconBmp,
                        contentDescription = null,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier
                            .size(40.dp)
                            .clip(RoundedCornerShape(6.dp)),
                    )
                    Spacer(Modifier.width(10.dp))
                } else {
                    Icon(
                        imageVector = Icons.Outlined.Star,
                        contentDescription = null,
                        tint = SteamOnlineGreen,
                        modifier = Modifier.size(28.dp),
                    )
                    Spacer(Modifier.width(10.dp))
                }
                Column {
                    Text(
                        text = "Başarım açıldı",
                        color = SteamLightBlue,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Bold,
                    )
                    Text(
                        text = item.name,
                        color = SteamTextPrimary,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

@Composable
private fun SteamShiftTabOverlay(
    steamAppId: Int,
    gameName: String,
    container: Container?,
    initialTab: Int,
    onClose: () -> Unit,
    onConnectJoin: (targetAppId: Int, connectString: String, lobbyId: Long) -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val inviteState = remember(container?.id) { SteamInviteState.createIfAvailable(container) }
    val pendingInvite by GameInviteNotificationManager.pending.collectAsState()

    var selectedTab by remember(initialTab) { mutableIntStateOf(initialTab) }
    var friends by remember { mutableStateOf<List<SteamLib.Friend>>(emptyList()) }
    var loadingFriends by remember { mutableStateOf(true) }
    var invitedIds by remember { mutableStateOf(emptySet<Long>()) }
    var statusBanner by remember { mutableStateOf<String?>(null) }

    var achievements by remember { mutableStateOf<List<Achievement>>(emptyList()) }
    var loadingAch by remember { mutableStateOf(true) }

    LaunchedEffect(steamAppId) {
        loadingFriends = true
        inviteState?.refresh()
        val loaded = SteamLib.friends(currentAppId = steamAppId, forceRefresh = true)
        friends = loaded
        loadingFriends = false
        Log.i(TAG, "OVERLAY_SHOWN=1 FRIENDS_LISTED=${loaded.size}")
    }

    LaunchedEffect(steamAppId) {
        loadingAch = true
        val list = SteamLib.achievementsForGame(context, steamAppId)
        achievements = list
        loadingAch = false
        if (selectedTab == 1) {
            Log.i(TAG, "ACH_SHOWN=1 count=${list.size}")
        }
    }

    LaunchedEffect(selectedTab, loadingAch) {
        if (selectedTab == 1 && !loadingAch) {
            Log.i(TAG, "ACH_SHOWN=1 count=${achievements.size}")
        }
    }

    // Scrim blocks all underlying game touches while the overlay is shown.
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xCC0B1016))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
            ) { onClose() },
        contentAlignment = Alignment.Center,
    ) {
        Surface(
            modifier = Modifier
                .fillMaxWidth(0.9f)
                .widthIn(max = 780.dp)
                .fillMaxHeight(0.88f)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                ) {},
            shape = RoundedCornerShape(12.dp),
            color = SteamBg,
            border = BorderStroke(1.dp, SteamLightBlue.copy(alpha = 0.22f)),
            shadowElevation = 16.dp,
        ) {
            Column(modifier = Modifier.fillMaxSize()) {
                // Header
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(SteamHeaderBg)
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Surface(
                        color = SteamBlue.copy(alpha = 0.18f),
                        shape = RoundedCornerShape(6.dp),
                        border = BorderStroke(1.dp, SteamLightBlue.copy(alpha = 0.4f)),
                    ) {
                        Text(
                            text = "STEAM",
                            color = SteamLightBlue,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.ExtraBold,
                            letterSpacing = 1.sp,
                            modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
                        )
                    }
                    Spacer(Modifier.width(10.dp))
                    Text(
                        text = gameName,
                        color = SteamTextPrimary,
                        fontSize = 15.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                    Spacer(Modifier.width(8.dp))
                    TextButton(
                        onClick = onClose,
                        modifier = Modifier.semantics { contentDescription = "Kapat" },
                        colors = ButtonDefaults.textButtonColors(contentColor = SteamLightBlue),
                        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp),
                    ) {
                        Icon(
                            imageVector = Icons.Outlined.Close,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp),
                        )
                        Spacer(Modifier.width(4.dp))
                        Text("Kapat", fontSize = 13.sp, fontWeight = FontWeight.Bold)
                    }
                }

                // Tab bar
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(SteamHeaderBg.copy(alpha = 0.7f))
                        .padding(horizontal = 14.dp, vertical = 6.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    val unlockedCount = achievements.count { it.isUnlocked }
                    OverlayTabChip(
                        label = "Arkadaşlar (${friends.size})",
                        icon = Icons.Outlined.Person,
                        selected = selectedTab == 0,
                        onClick = { selectedTab = 0 },
                    )
                    OverlayTabChip(
                        label = "Başarımlar ($unlockedCount/${achievements.size})",
                        icon = Icons.Outlined.Star,
                        selected = selectedTab == 1,
                        onClick = { selectedTab = 1 },
                    )
                }

                // Pending incoming invite banner (if any)
                pendingInvite?.let { invite ->
                    val inviter = remember(invite.fromSteamId) {
                        SteamLib.friendName(invite.fromSteamId) ?: invite.fromSteamId.toString()
                    }
                    Surface(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 14.dp, vertical = 8.dp),
                        color = SteamCardAltBg,
                        shape = RoundedCornerShape(8.dp),
                        border = BorderStroke(1.dp, SteamBlue.copy(alpha = 0.45f)),
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = inviter,
                                    color = SteamTextPrimary,
                                    fontSize = 14.sp,
                                    fontWeight = FontWeight.Bold,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                Text(
                                    text = "Oyuna davet etti",
                                    color = SteamLightBlue,
                                    fontSize = 12.sp,
                                    maxLines = 1,
                                )
                            }
                            Button(
                                onClick = {
                                    scope.launch {
                                        val lobby = invite.lobbyId
                                        val handled = if (SteamOverlayClient.isAvailable()) {
                                            if (lobby != null) {
                                                SteamOverlayClient.acceptInvite(lobby, invite.fromSteamId)
                                            } else {
                                                SteamOverlayClient.acceptRichPresenceJoin(invite.fromSteamId, invite.connectString)
                                            }
                                        } else {
                                            false
                                        }
                                        GameInviteNotificationManager.clear()
                                        if (!handled) {
                                            onConnectJoin(steamAppId, invite.connectString, lobby ?: 0L)
                                        }
                                    }
                                },
                                colors = ButtonDefaults.buttonColors(containerColor = SteamGreen),
                                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 4.dp),
                                modifier = Modifier.height(34.dp),
                            ) {
                                Text("Kabul", fontSize = 12.sp, fontWeight = FontWeight.Bold)
                            }
                            Spacer(Modifier.width(6.dp))
                            TextButton(
                                onClick = { GameInviteNotificationManager.clear() },
                                colors = ButtonDefaults.textButtonColors(contentColor = SteamTextSecondary),
                                contentPadding = PaddingValues(horizontal = 8.dp, vertical = 4.dp),
                                modifier = Modifier.height(34.dp),
                            ) {
                                Text("Reddet", fontSize = 12.sp)
                            }
                        }
                    }
                }

                statusBanner?.let { msg ->
                    Text(
                        text = msg,
                        color = SteamLightBlue,
                        fontSize = 12.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.padding(horizontal = 14.dp, vertical = 4.dp),
                    )
                }

                Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
                    if (selectedTab == 0) {
                        FriendsTabContent(
                            friends = friends,
                            loading = loadingFriends,
                            invitedIds = invitedIds,
                            onJoin = { friend ->
                                scope.launch {
                                    val handled = if (inviteState != null && SteamOverlayClient.isAvailable()) {
                                        SteamOverlayClient.acceptInvite(friend.lobbyId, friend.steamId)
                                    } else {
                                        false
                                    }
                                    if (!handled) {
                                        onConnectJoin(
                                            if (friend.playingAppId > 0) friend.playingAppId else steamAppId,
                                            friend.connectString,
                                            friend.lobbyId,
                                        )
                                    } else {
                                        onClose()
                                    }
                                }
                            },
                            onInvite = { friend ->
                                scope.launch {
                                    val ok = if (inviteState != null && SteamOverlayClient.isAvailable()) {
                                        inviteState.invite(friend.steamId)
                                        inviteState.lastError == null
                                    } else {
                                        SteamLib.inviteFriend(friend.steamId)
                                    }
                                    if (ok) {
                                        invitedIds = invitedIds + friend.steamId
                                        statusBanner = "${friend.name}: davet gönderildi"
                                    } else {
                                        statusBanner = context.getString(R.string.steam_invite_failed)
                                    }
                                }
                            },
                        )
                    } else {
                        AchievementsTabContent(
                            achievements = achievements,
                            loading = loadingAch,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun OverlayTabChip(
    label: String,
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    selected: Boolean,
    onClick: () -> Unit,
) {
    Surface(
        onClick = onClick,
        shape = RoundedCornerShape(16.dp),
        color = if (selected) SteamBlue.copy(alpha = 0.22f) else Color.Transparent,
        border = BorderStroke(1.dp, if (selected) SteamBlue else Color.White.copy(alpha = 0.12f)),
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = if (selected) SteamLightBlue else SteamTextSecondary,
                modifier = Modifier.size(15.dp),
            )
            Spacer(Modifier.width(6.dp))
            Text(
                text = label,
                color = if (selected) SteamLightBlue else SteamTextSecondary,
                fontSize = 12.sp,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
            )
        }
    }
}

@Composable
private fun FriendsTabContent(
    friends: List<SteamLib.Friend>,
    loading: Boolean,
    invitedIds: Set<Long>,
    onJoin: (SteamLib.Friend) -> Unit,
    onInvite: (SteamLib.Friend) -> Unit,
) {
    when {
        loading -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            CircularProgressIndicator(color = SteamBlue, modifier = Modifier.size(28.dp))
        }
        friends.isEmpty() -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Text("Arkadaş bulunamadı", color = SteamTextSecondary, fontSize = 13.sp)
        }
        else -> LazyColumn(
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            items(friends, key = { it.steamId }) { friend ->
                FriendRow(
                    friend = friend,
                    invited = friend.steamId in invitedIds,
                    onJoin = { onJoin(friend) },
                    onInvite = { onInvite(friend) },
                )
            }
        }
    }
}

@Composable
private fun FriendRow(
    friend: SteamLib.Friend,
    invited: Boolean,
    onJoin: () -> Unit,
    onInvite: () -> Unit,
) {
    var showInfo by remember { mutableStateOf(false) }
    val avatar = rememberSteamImage(friend.avatarUrl)
    val statusColor = when {
        friend.isInGame -> SteamOnlineGreen
        friend.isOnline -> SteamLightBlue
        else -> SteamTextSecondary
    }
    val statusText = when {
        friend.inOurLobby -> "Lobinizde"
        friend.isJoinable -> "Katılınabilir · ${friend.gameName.ifBlank { "Oyun" }}"
        friend.isInGame -> "Oyunda: ${friend.gameName.ifBlank { friend.playingAppId.toString() }}"
        invited -> "Davet gönderildi"
        friend.isOnline -> "Çevrimiçi"
        else -> "Çevrimdışı"
    }

    Surface(
        shape = RoundedCornerShape(8.dp),
        color = SteamCardBg,
        border = BorderStroke(1.dp, Color.White.copy(alpha = 0.06f)),
    ) {
        Column(modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(modifier = Modifier.size(40.dp)) {
                    if (avatar != null) {
                        Image(
                            bitmap = avatar,
                            contentDescription = null,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier
                                .fillMaxSize()
                                .clip(CircleShape)
                                .border(1.5.dp, statusColor, CircleShape),
                        )
                    } else {
                        Box(
                            modifier = Modifier
                                .fillMaxSize()
                                .clip(CircleShape)
                                .background(SteamCardAltBg)
                                .border(1.5.dp, statusColor, CircleShape),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                text = friend.name.take(1).uppercase(),
                                color = SteamTextPrimary,
                                fontSize = 15.sp,
                                fontWeight = FontWeight.Bold,
                            )
                        }
                    }
                    Box(
                        modifier = Modifier
                            .size(10.dp)
                            .align(Alignment.BottomEnd)
                            .clip(CircleShape)
                            .background(statusColor)
                            .border(1.dp, SteamCardBg, CircleShape),
                    )
                }
                Spacer(Modifier.width(10.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = friend.name,
                        color = SteamTextPrimary,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        text = statusText,
                        color = statusColor,
                        fontSize = 12.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                if (friend.isJoinable) {
                    Spacer(Modifier.width(8.dp))
                    Button(
                        onClick = onJoin,
                        colors = ButtonDefaults.buttonColors(containerColor = SteamGreen),
                        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp),
                        modifier = Modifier.height(32.dp),
                    ) {
                        Text("Oyuna katıl", fontSize = 11.sp, fontWeight = FontWeight.Bold)
                    }
                } else if (friend.isOnline && !friend.inOurLobby) {
                    Spacer(Modifier.width(8.dp))
                    Button(
                        onClick = onInvite,
                        enabled = !invited,
                        colors = ButtonDefaults.buttonColors(containerColor = SteamBlue),
                        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp),
                        modifier = Modifier.height(32.dp),
                    ) {
                        Text(if (invited) "Gönderildi" else "Davet et", fontSize = 11.sp, fontWeight = FontWeight.Bold)
                    }
                }
                IconButton(
                    onClick = { showInfo = !showInfo },
                    modifier = Modifier.size(32.dp),
                ) {
                    Icon(
                        imageVector = Icons.Outlined.Info,
                        contentDescription = "Detay",
                        tint = SteamTextSecondary,
                        modifier = Modifier.size(18.dp),
                    )
                }
            }
            if (showInfo) {
                Spacer(Modifier.height(4.dp))
                Text(
                    text = buildString {
                        append("SteamID: ${friend.steamId}")
                        if (friend.playingAppId > 0) append(" · AppID: ${friend.playingAppId}")
                        if (friend.lobbyId != 0L) append(" · Lobi: ${friend.lobbyId}")
                    },
                    color = SteamTextSecondary,
                    fontSize = 11.sp,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

@Composable
private fun AchievementsTabContent(
    achievements: List<Achievement>,
    loading: Boolean,
) {
    when {
        loading -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            CircularProgressIndicator(color = SteamBlue, modifier = Modifier.size(28.dp))
        }
        achievements.isEmpty() -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Text("Bu oyunda başarım yok", color = SteamTextSecondary, fontSize = 13.sp)
        }
        else -> {
            val unlocked = achievements.count { it.isUnlocked }
            val progress = unlocked.toFloat() / achievements.size.toFloat()
            Column(modifier = Modifier.fillMaxSize()) {
                Column(modifier = Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp)) {
                    Text(
                        text = "$unlocked / ${achievements.size} açıldı",
                        color = SteamTextPrimary,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Bold,
                    )
                    Spacer(Modifier.height(6.dp))
                    LinearProgressIndicator(
                        progress = { progress },
                        modifier = Modifier.fillMaxWidth().height(6.dp).clip(RoundedCornerShape(3.dp)),
                        color = SteamBlue,
                        trackColor = SteamCardAltBg,
                    )
                }
                LazyColumn(
                    modifier = Modifier.weight(1f).fillMaxWidth(),
                    contentPadding = PaddingValues(horizontal = 14.dp, vertical = 4.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    items(achievements, key = { it.name ?: it.displayName }) { ach ->
                        AchievementRow(ach)
                    }
                }
            }
        }
    }
}

@Composable
private fun AchievementRow(ach: Achievement) {
    var showInfo by remember { mutableStateOf(false) }
    val iconUrl = if (ach.isUnlocked) ach.icon else (ach.iconGray ?: ach.icon)
    val iconBmp = rememberSteamImage(iconUrl)
    val title = if (ach.hidden && !ach.isUnlocked) "Gizli Başarım" else ach.displayName
    val subtitle = when {
        ach.isUnlocked -> {
            val dt = ach.getFormattedUnlockDateTime()
            if (dt != null) "Açıldı · ${dt.first}" else "Açıldı"
        }
        ach.hasProgress -> "${ach.progressCurrent?.toInt() ?: 0} / ${ach.progressMax?.toInt() ?: 0}"
        else -> "Kilitli"
    }

    Surface(
        shape = RoundedCornerShape(8.dp),
        color = SteamCardBg,
        border = BorderStroke(
            1.dp,
            if (ach.isUnlocked) SteamOnlineGreen.copy(alpha = 0.35f) else Color.White.copy(alpha = 0.06f),
        ),
    ) {
        Column(modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(
                    modifier = Modifier
                        .size(42.dp)
                        .clip(RoundedCornerShape(6.dp))
                        .background(SteamCardAltBg)
                        .alpha(if (ach.isUnlocked) 1f else 0.65f),
                    contentAlignment = Alignment.Center,
                ) {
                    if (iconBmp != null) {
                        Image(
                            bitmap = iconBmp,
                            contentDescription = null,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier.fillMaxSize(),
                        )
                    } else {
                        Icon(
                            imageVector = if (ach.isUnlocked) Icons.Outlined.Star else Icons.Outlined.Lock,
                            contentDescription = null,
                            tint = if (ach.isUnlocked) SteamOnlineGreen else SteamTextSecondary,
                            modifier = Modifier.size(20.dp),
                        )
                    }
                }
                Spacer(Modifier.width(10.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = title,
                        color = if (ach.isUnlocked) SteamTextPrimary else SteamTextPrimary.copy(alpha = 0.8f),
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        text = subtitle,
                        color = if (ach.isUnlocked) SteamOnlineGreen else SteamTextSecondary,
                        fontSize = 12.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                IconButton(
                    onClick = { showInfo = !showInfo },
                    modifier = Modifier.size(32.dp),
                ) {
                    Icon(
                        imageVector = Icons.Outlined.Info,
                        contentDescription = "Detay",
                        tint = SteamTextSecondary,
                        modifier = Modifier.size(18.dp),
                    )
                }
            }
            if (showInfo) {
                Spacer(Modifier.height(4.dp))
                val desc = if (ach.hidden && !ach.isUnlocked) {
                    "Gizli başarım — açıldığında detayları görünür."
                } else {
                    ach.description.ifBlank { "Açıklama yok" }
                }
                Text(
                    text = desc,
                    color = SteamTextSecondary,
                    fontSize = 12.sp,
                )
            }
        }
    }
}
