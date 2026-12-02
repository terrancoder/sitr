package com.sitrshield.app.ui

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.os.PersistableBundle
import android.view.WindowManager
import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import com.sitrshield.app.HouseholdActions
import com.sitrshield.app.R
import com.sitrshield.app.SitrApp
import com.sitrshield.app.UiCtx
import com.sitrshield.app.sync.SyncWorker
import com.sitrshield.core.SitrResult
import com.sitrshield.core.gate.Gate
import com.sitrshield.core.gate.MutationKind
import com.sitrshield.core.categories.OptionalLists
import com.sitrshield.core.household.ChildPolicy
import com.sitrshield.core.household.Household
import com.sitrshield.core.household.HouseholdState
import com.sitrshield.core.sync.CodeInput
import com.sitrshield.core.sync.Entitlement
import com.sitrshield.core.sync.FamilyPlan
import com.sitrshield.core.sync.QrCode
import com.sitrshield.core.sync.SyncStatus
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.text.DateFormat
import java.util.Date
import kotlin.math.floor

/** The corner of a text field and of the button beside it. */
private val FieldShape = RoundedCornerShape(14.dp)

/**
 * Sitr Family — household create/join, shared lists, guardian PIN,
 * pairing code (guardian-only, PIN-gated: possession IS membership),
 * and sync status. Sync failures state plainly that filtering stays
 * fully active on this device.
 */
@Composable
fun FamilyScreen(ctx: UiCtx) {
    ScreenTitle("Sitr Family")
    Spacer(Modifier.height(14.dp))

    if (ctx.settings.household == null || ctx.settings.role == null) {
        NoHousehold(ctx)
    } else {
        InHousehold(ctx)
    }
}

@Composable
private fun NoHousehold(ctx: UiCtx) {
    var code by rememberSaveable { mutableStateOf("") }
    // No role until one is picked: a Join tapped without looking made a
    // child's phone a guardian phone (two-phone test, 2026-11-28).
    var joinAsChild by rememberSaveable { mutableStateOf<Boolean?>(null) }
    var token by rememberSaveable { mutableStateOf("") }
    // One message per card, under its own button: a join error printed
    // below the Create card sat under the tab bar.
    var joinError by remember { mutableStateOf<String?>(null) }
    var createError by remember { mutableStateOf<String?>(null) }
    var creating by remember { mutableStateOf(false) }
    var confirmMove by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    fun create(replace: Boolean) {
        val input = token
        creating = true
        scope.launch {
            val created = withContext(Dispatchers.IO) { ctx.actions.createHousehold(input, replace) }
            creating = false
            when (created) {
                HouseholdActions.CreateOutcome.Created -> token = ""
                HouseholdActions.CreateOutcome.ConfirmMove -> confirmMove = true
                is HouseholdActions.CreateOutcome.Refused -> createError = created.message.sentence()
            }
        }
    }

    Text(
        "A household shares its allow/block lists, its guardian PIN and the " +
            "guardian's settings for child phones across every device, " +
            "end-to-end encrypted — the sync server " +
            "cannot read them.",
        style = MaterialTheme.typography.bodyMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
    Spacer(Modifier.height(18.dp))

    SitrCard(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        CardTitle("Join a household")
        OutlinedTextField(
            value = code,
            onValueChange = { code = it; joinError = null },
            placeholder = { Text("Pairing code (XXXX-XXXX-…)") },
            trailingIcon = {
                // Read only on tap: Android 12+ shows a toast on every clipboard read.
                TextButton(onClick = {
                    context.getSystemService(ClipboardManager::class.java).primaryClip
                        ?.takeIf { it.itemCount > 0 }
                        ?.getItemAt(0)?.coerceToText(context)?.toString()?.trim()
                        ?.let { code = it; joinError = null }
                }) { Text("Paste") }
            },
            shape = FieldShape,
            modifier = Modifier.fillMaxWidth(),
        )
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            RoleChoice("Guardian", chosen = joinAsChild == false, Modifier.weight(1f)) {
                joinAsChild = false; joinError = null
            }
            RoleChoice("Child device", chosen = joinAsChild == true, Modifier.weight(1f)) {
                joinAsChild = true; joinError = null
            }
        }
        PrimaryButton(
            "Join",
            onClick = {
                val asChild = joinAsChild
                if (asChild == null) {
                    joinError = "Choose Guardian or Child device first."
                    return@PrimaryButton
                }
                ctx.attemptJoin {
                    when (val joined = ctx.actions.joinHousehold(
                        code, if (asChild) "child" else "guardian",
                    )) {
                        is SitrResult.Err -> joinError = joined.message.sentence()
                        is SitrResult.Ok -> {}
                    }
                }
            },
        )
        joinError?.let { Text(it, color = ProtectionRed, style = MaterialTheme.typography.bodyMedium) }
        if (joinAsChild == true) {
            Note("Joining as a child device clears this phone's own \"Always allow\" list.")
        }
    }

    Spacer(Modifier.height(14.dp))
    SitrCard(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        CardTitle("Create a household")
        Text(
            "Creating a household on the official sync server uses your Sitr " +
                "Family subscription code, from the welcome page after you " +
                "subscribed on sitrshield.com. A Sitr Family token " +
                "(sitr-ent-v1.…) still works too.",
            style = MaterialTheme.typography.bodyMedium,
        )
        OutlinedTextField(
            value = token,
            onValueChange = { token = it; createError = null },
            label = { Text("Subscription code or token") },
            placeholder = { Text("xxxxxxxx-xxxx-… or sitr-ent-v1.…") },
            singleLine = true,
            enabled = !creating,
            shape = FieldShape,
            modifier = Modifier.fillMaxWidth(),
        )
        PrimaryButton(
            if (creating) "Checking the subscription…" else "Create household",
            enabled = !creating,
            onClick = {
                if (Entitlement.classifyCodeInput(token) is CodeInput.Code) {
                    // A code is entering a subscription code: gated like the PIN.
                    ctx.attempt(Gate.SUBSCRIPTION_GATED_AS, "Create a household") { create(replace = false) }
                } else {
                    when (val created = ctx.actions.createHousehold(token)) {
                        is HouseholdActions.CreateOutcome.Refused -> createError = created.message.sentence()
                        else -> {}
                    }
                }
            },
        )
        createError?.let {
            Text(
                it,
                color = ProtectionRed,
                style = MaterialTheme.typography.bodyMedium,
                modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
            )
        }
    }
    if (confirmMove) {
        AlertDialog(
            onDismissRequest = { confirmMove = false },
            title = { Text("Renew on this phone?") },
            text = {
                Text(
                    "This subscription is renewed by another claim: another device, or " +
                        "this phone before it left a household (a new household with the " +
                        "same subscription in the same month always needs this). Move the " +
                        "renewals to this phone? This can be moved once every 180 days.",
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    confirmMove = false
                    ctx.attempt(Gate.SUBSCRIPTION_GATED_AS, "Renew on this phone") { create(replace = true) }
                }) { Text("Move to this phone") }
            },
            dismissButton = { TextButton(onClick = { confirmMove = false }) { Text("Cancel") } },
        )
    }
}

/**
 * The guardian's settings for every child phone (policy.child). Turning
 * something on, or asking for the lock, is gated like adding a household
 * rule; turning something off, or asking to unlock, like removing one.
 */
@Composable
private fun ChildPhones(ctx: UiCtx, household: HouseholdState) {
    val policy = household.child ?: ctx.settings.childPolicy ?: ChildPolicy()
    var error by remember { mutableStateOf<String?>(null) }
    fun done(r: SitrResult<Unit>) { error = (r as? SitrResult.Err)?.message }
    fun set(on: Boolean, offTitle: String, change: (ChildPolicy) -> ChildPolicy) {
        if (on) ctx.attempt(MutationKind.ADD_HOUSEHOLD_RULE, "") { done(ctx.actions.setChildFilters(change)) }
        else ctx.attempt(MutationKind.REMOVE_HOUSEHOLD_RULE, offTitle) { done(ctx.actions.setChildFilters(change)) }
    }
    fun List<String>.with(key: String, on: Boolean) = if (on) this + key else this - key

    SitrCard(verticalArrangement = Arrangement.Top) {
        Note(
            "These settings replace the filter settings on every child phone in this " +
                "household. Anything you leave off here is turned off on the child phones " +
                "too, even if it was switched on there. A change reaches a child phone at " +
                "its next sync, within about 30 minutes, or at once with \"Sync now\" on " +
                "that phone.",
        )
        SwitchRow("Strict Search", policy.strictSearch, strong = true, onCheckedChange = { on ->
            set(on, "Turn off Strict Search on child phones") { it.copy(strictSearch = on) }
        })
        RowDivider()
        for ((key, label) in SitrApp.MEDIA_SITES) {
            SwitchRow("Images and video off on $label", key in policy.mediaOff, onCheckedChange = { on ->
                set(on, "Turn on images and video on $label on child phones") {
                    it.copy(mediaOff = it.mediaOff.with(key, on))
                }
            })
        }
        SwitchRow("Block Reels in the Facebook app", policy.reelsOff, onCheckedChange = { on ->
            set(on, "Turn off Reels blocking on child phones") { it.copy(reelsOff = on) }
        })
        Note("Reels blocking works on a child phone where Sitr guard (Child lock, step 2) is on.")
        RowDivider()
        for (list in OptionalLists.ALL) {
            SwitchRow(list.title, list.id in policy.optionalLists, onCheckedChange = { on ->
                set(on, "Turn off ${list.title} on child phones") {
                    it.copy(optionalLists = it.optionalLists.with(list.id, on))
                }
            })
        }
    }

    Spacer(Modifier.height(14.dp))
    val hasPin = household.pin != null
    SitrCard {
        CardTitle("Lock child phones")
        // Never "locked": this phone knows only what was asked and who confirmed it.
        val lock = policy.lock
        Text(
            if (lock == null) "Not requested"
            else "${if (lock.on) "Lock" else "Unlock"} requested at " +
                "${DateFormat.getTimeInstance(DateFormat.SHORT).format(Date(lock.at))}, " +
                "confirmed by ${ChildPolicy.confirmed(policy)} phone(s)",
            style = MaterialTheme.typography.bodyMedium,
        )
        Note(
            "The lock needs steps 1 and 2 of Child lock (always-on VPN and Sitr guard) " +
                "done once on the child's phone; until then that phone waits and then locks " +
                "by itself. This phone sees only what was asked and how many phones " +
                "confirmed it, not whether a phone is locked now.",
        )
        if (!hasPin) Note(HouseholdActions.NEEDS_PIN_FOR_LOCK, color = ProtectionRed)
        PrimaryButton("Lock child phones", enabled = hasPin, onClick = {
            ctx.attempt(MutationKind.ADD_HOUSEHOLD_RULE, "") { done(ctx.actions.requestChildLock(true)) }
        })
        SecondaryButton("Unlock child phones", enabled = hasPin, onClick = {
            ctx.attempt(MutationKind.REMOVE_HOUSEHOLD_RULE, "Unlock child phones") {
                done(ctx.actions.requestChildLock(false))
            }
        })
    }
    error?.let {
        Spacer(Modifier.height(12.dp))
        Text(it, color = ProtectionRed, style = MaterialTheme.typography.bodyMedium)
    }
}

/** One of the two roles to join as. The chosen one is tinted and ticked. */
@Composable
private fun RoleChoice(label: String, chosen: Boolean, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val primary = MaterialTheme.colorScheme.primary
    OutlinedButton(
        onClick = onClick,
        modifier = modifier
            .heightIn(min = 48.dp)
            .semantics { selected = chosen },
        colors = ButtonDefaults.outlinedButtonColors(
            containerColor = if (chosen) primary.copy(alpha = 0.1f) else MaterialTheme.colorScheme.surfaceContainerLow,
            contentColor = if (chosen) primary else MaterialTheme.colorScheme.onSurface,
        ),
        border = BorderStroke(1.dp, if (chosen) primary else MaterialTheme.colorScheme.outline),
    ) {
        if (chosen) {
            Icon(painterResource(R.drawable.ic_check), contentDescription = null, modifier = Modifier.size(16.dp))
            Spacer(Modifier.width(6.dp))
        }
        Text(label, maxLines = 1)
    }
}

@Composable
private fun InHousehold(ctx: UiCtx) {
    val household = ctx.settings.household ?: return
    val role = ctx.settings.role ?: return
    val isGuardian = role == "guardian"
    var revealedCode by remember { mutableStateOf<String?>(null) }
    var newPin by remember { mutableStateOf("") }
    var message by remember { mutableStateOf<String?>(null) }
    // The message prints below Leave, off-screen: scroll it into view.
    val messageView = remember { BringIntoViewRequester() }
    LaunchedEffect(message) { if (message != null) messageView.bringIntoView() }
    var hashing by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    SitrCard(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            IconBadge(R.drawable.ic_nav_family, MaterialTheme.colorScheme.primary)
            Column {
                CardTitle("${role.replaceFirstChar { it.uppercase() }} device")
                Text(
                    "${household.devices.size}/${Household.MAX_HOUSEHOLD_DEVICES} devices " +
                        "enrolled (fair use).",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        // How many of the household's places are taken.
        Box(
            Modifier
                .fillMaxWidth()
                .height(6.dp)
                .clip(RoundedCornerShape(3.dp))
                .background(MaterialTheme.colorScheme.outlineVariant),
        ) {
            Box(
                Modifier
                    .fillMaxWidth(
                        (household.devices.size.toFloat() / Household.MAX_HOUSEHOLD_DEVICES).coerceIn(0f, 1f)
                    )
                    .fillMaxHeight()
                    .clip(RoundedCornerShape(3.dp))
                    .background(MaterialTheme.colorScheme.primary),
            )
        }
        RowDivider()
        Text(
            ctx.settings.syncStatus.describe { at ->
                DateFormat.getDateTimeInstance().format(Date(at.toLong()))
            },
            style = MaterialTheme.typography.bodyMedium,
        )
        SecondaryButton("Sync now", onClick = { SyncWorker.kick(ctx.app) })
    }

    // The code lives outside the settings: re-read it on every settings
    // change and resume, and after this screen saves or removes it.
    var codeEdits by remember { mutableIntStateOf(0) }
    val holdsCode = remember(ctx.settings, ctx.resumes, codeEdits) { ctx.app.secretStore.loadSubscription() != null }
    FamilyPlanBlock(ctx, isGuardian, holdsCode, { codeEdits++ }) { message = it }

    // Joined but never synced: this phone doesn't have the household's
    // PIN and lists yet, so there is nothing here it may change.
    val waiting = Household.isJoinPlaceholder(household)
    if (waiting && ctx.settings.syncStatus.state != SyncStatus.State.NOT_FOUND) {
        Spacer(Modifier.height(14.dp))
        SitrCard {
            Text(HouseholdActions.WAITING_FOR_FIRST_SYNC, style = MaterialTheme.typography.bodyMedium)
        }
    }

    if (isGuardian && !waiting) {
        Spacer(Modifier.height(14.dp))
        SitrCard {
            CardTitle("Pairing")
            if (revealedCode == null) {
                PrimaryButton("Show pairing code", onClick = {
                    ctx.requirePin("Show the pairing code") {
                        revealedCode = ctx.actions.pairingCode()
                    }
                })
            } else {
                // The code IS household membership: keep it out of screenshots
                // and the recents preview for as long as it is on screen.
                val window = LocalActivity.current?.window
                DisposableEffect(Unit) {
                    window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    onDispose { window?.clearFlags(WindowManager.LayoutParams.FLAG_SECURE) }
                }
                val code = revealedCode!!
                val context = LocalContext.current
                var copied by remember { mutableStateOf(false) }
                // Selectable, so it can be copied instead of retyped by hand.
                SelectionContainer {
                    Text(
                        code,
                        style = MaterialTheme.typography.titleMedium,
                        fontFamily = FontFamily.Monospace,
                    )
                }
                PairingQr(code, Modifier.align(Alignment.CenterHorizontally))
                // Sitr for Android has no camera permission and does not scan.
                Note(
                    "The other phone can also scan this QR code: with its camera " +
                        "app (then copy the text), or with the Sitr app on an iPhone.",
                )
                SecondaryButton("Copy code", onClick = {
                    copySensitive(context, "Sitr pairing code", code)
                    // Android 13+ confirms a copy itself; say it only below that.
                    copied = Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU
                })
                if (copied) Note("Copied.")
                Note(
                    "Paste it on the other phone under Sitr Family → Join a household. " +
                        "The clipboard keeps the code until something else is copied.",
                )
                Text(
                    "Anyone with this code IS a member of your household — " +
                        "treat it like a house key.",
                    style = MaterialTheme.typography.bodySmall,
                    color = ProtectionRed,
                )
                TextButton(onClick = { revealedCode = null }) { Text("Hide") }
            }
        }

        Spacer(Modifier.height(14.dp))
        val hasPin = household.pin != null
        SitrCard {
            CardTitle(if (hasPin) "Change the guardian PIN" else "Set a guardian PIN")
            Text(
                if (hasPin)
                    "A PIN is set. It gates loosening actions on every household device."
                else
                    "No PIN set. A PIN adds friction against casual loosening — " +
                        "on its own it is not a security boundary. With the child " +
                        "lock on a child's phone, it is the only way to switch " +
                        "protection off.",
                style = MaterialTheme.typography.bodyMedium,
            )
            // The order, spelled out: people could not tell whether the PIN
            // dialog wanted the old PIN or the new one again.
            Note(
                if (hasPin)
                    "1. Type the new PIN below and tap Change PIN.\n" +
                        "2. Sitr asks for your current (old) PIN to confirm.\n" +
                        "3. The new PIN then works on every household device once they sync."
                else
                    "Type a PIN below and tap Set PIN. It then works on every " +
                        "household device once they sync.",
            )
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                // Left readable on purpose: there is no "repeat PIN" field,
                // and a mistyped PIN nobody can see would lock the guardian
                // out of every loosening action. The password keyboard still
                // stops the keyboard from learning it.
                OutlinedTextField(
                    value = newPin,
                    onValueChange = { newPin = it; message = null },
                    placeholder = { Text(if (hasPin) "New PIN (4–32 characters)" else "PIN (4–32 characters)") },
                    keyboardOptions = PinKeyboard,
                    singleLine = true,
                    enabled = !hashing,
                    shape = FieldShape,
                    modifier = Modifier.weight(1f),
                )
                Button(
                    // New PIN first, then the current one in the dialog.
                    enabled = !hashing && newPin.isNotEmpty(),
                    shape = FieldShape,
                    modifier = Modifier.heightIn(min = 56.dp),
                    onClick = {
                        ctx.attempt(MutationKind.CHANGE_PIN, CHANGE_PIN_TITLE) {
                            val entered = newPin
                            hashing = true
                            scope.launch {
                                // PBKDF2 — seconds on a budget phone, so not here
                                // on the main thread.
                                val created = withContext(Dispatchers.Default) {
                                    ctx.actions.createPinRecord(entered)
                                }
                                hashing = false
                                when (created) {
                                    is SitrResult.Err -> message = created.message.sentence()
                                    is SitrResult.Ok -> {
                                        ctx.actions.setPin(created.value)
                                        newPin = ""
                                        message = "PIN updated."
                                    }
                                }
                            }
                        }
                    },
                ) { Text(if (hashing) "Saving…" else if (hasPin) "Change PIN" else "Set PIN") }
            }
        }

        Spacer(Modifier.height(24.dp))
        SectionLabel("Household lists")
        SitrCard(borderColor = ListTone.ALLOW.edge()) {
            DomainListEditor(
                title = "Household allow list",
                tone = ListTone.ALLOW,
                domains = household.allowDomains,
                refuse = ctx.app::alwaysBlocked,
                onAdd = { domain, done ->
                    // An allow rule beats every list block except adult
                    // (on Android also gambling and dating), so it is loosening:
                    // same kind the extension gates it with (PIN when set).
                    ctx.attempt(
                        MutationKind.ADD_DEVICE_ALLOW_RULE,
                        "Allow $domain on every household device",
                    ) {
                        when (val added = ctx.actions.addHouseholdDomain(allow = true, domain = domain)) {
                            is SitrResult.Err -> message = added.message.sentence()
                            is SitrResult.Ok -> done()
                        }
                    }
                },
                onRemove = { domain ->
                    ctx.attempt(MutationKind.REMOVE_HOUSEHOLD_RULE, "Remove $domain") {
                        ctx.actions.removeHouseholdDomain(allow = true, domain = domain)
                    }
                },
            )
        }
        Spacer(Modifier.height(14.dp))
        SitrCard(borderColor = ListTone.BLOCK.edge()) {
            DomainListEditor(
                title = "Household block list",
                tone = ListTone.BLOCK,
                domains = household.blockDomains,
                onAdd = { domain, done ->
                    ctx.attempt(MutationKind.ADD_HOUSEHOLD_RULE, "") {
                        when (val added = ctx.actions.addHouseholdDomain(allow = false, domain = domain)) {
                            is SitrResult.Err -> message = added.message.sentence()
                            is SitrResult.Ok -> done()
                        }
                    }
                },
                onRemove = { domain ->
                    ctx.attempt(MutationKind.REMOVE_HOUSEHOLD_RULE, "Remove $domain") {
                        ctx.actions.removeHouseholdDomain(allow = false, domain = domain)
                    }
                },
            )
        }

        Spacer(Modifier.height(24.dp))
        SectionLabel("Child phones")
        ChildPhones(ctx, household)

        Spacer(Modifier.height(24.dp))
        SectionLabel("Devices")
        SitrCard {
            // Beside the count: the list holds only random ids, so the only way
            // to free a gone device's place is to clear it and let the live
            // devices add themselves back. Gated like changing the PIN.
            Note(
                "Use this when a phone is gone (lost, sold, Sitr removed) but still " +
                    "takes a place. The list empties; every phone still in the household " +
                    "adds itself back at its next sync, within about 30 minutes. " +
                    "Nothing is removed from any phone.",
            )
            SecondaryButton("Reset device list", onClick = {
                ctx.attempt(Gate.REFRESH_DEVICE_LIST_GATED_AS, "Reset the device list") {
                    message = when (val done = ctx.actions.refreshDeviceList()) {
                        is SitrResult.Err -> done.message
                        is SitrResult.Ok -> {
                            val n = ctx.app.repository.current().household?.devices?.size ?: 0
                            "The household now lists $n ${if (n == 1) "device" else "devices"}. " +
                                "The number rises again as its devices sync."
                        }
                    }
                }
            })
        }
    }

    Spacer(Modifier.height(18.dp))
    var confirmLeave by remember { mutableStateOf(false) }
    OutlinedButton(
        onClick = {
            if (ctx.settings.childLock) {
                message = "Turn off the child lock before you leave the household."
            } else if (holdsCode) {
                // The warning first; the PIN (when set) after it.
                confirmLeave = true
            } else {
                val asPlaceholder = ctx.actions.leavesAsJoinPlaceholder()
                ctx.attempt(MutationKind.LEAVE_HOUSEHOLD, "Leave the household") {
                    // The PIN dialog is the confirmation when there is a PIN.
                    if (household.pin == null) confirmLeave = true
                    else (ctx.actions.leaveHousehold(asPlaceholder) as? SitrResult.Err)?.let { message = it.message }
                }
            }
        },
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp),
        colors = ButtonDefaults.outlinedButtonColors(contentColor = ProtectionRed),
        border = BorderStroke(1.dp, ProtectionRed.copy(alpha = 0.5f)),
    ) {
        Icon(painterResource(R.drawable.ic_exit), contentDescription = null, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(8.dp))
        Text("Leave household")
    }
    if (confirmLeave) {
        AlertDialog(
            onDismissRequest = { confirmLeave = false },
            title = { Text("Leave this household?") },
            text = {
                Text(
                    "This phone forgets the household. If no other device has the " +
                        "pairing code, the household can't be joined again." +
                        if (holdsCode) "\n\nThis phone renews the Family plan. Leaving removes " +
                            "the subscription code from it, and the household runs only " +
                            "until its end date unless the code is entered on another " +
                            "guardian device." else "",
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    confirmLeave = false
                    // Again: the dialog can sit open past the wait's window.
                    val asPlaceholder = ctx.actions.leavesAsJoinPlaceholder()
                    ctx.attempt(MutationKind.LEAVE_HOUSEHOLD, "Leave the household") {
                        (ctx.actions.leaveHousehold(asPlaceholder) as? SitrResult.Err)?.let { message = it.message }
                    }
                }) { Text("Leave") }
            },
            dismissButton = { TextButton(onClick = { confirmLeave = false }) { Text("Cancel") } },
        )
    }

    message?.let {
        Spacer(Modifier.height(12.dp))
        Text(it, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.bringIntoViewRequester(messageView))
    }
}

/**
 * The Family plan: the household's end date and the specification's texts
 * (FamilyPlan.view), and on a guardian device the code controls, each
 * gated as Gate.SUBSCRIPTION_GATED_AS.
 */
@Composable
private fun FamilyPlanBlock(
    ctx: UiCtx,
    isGuardian: Boolean,
    holdsCode: Boolean,
    codeChanged: () -> Unit,
    say: (String) -> Unit,
) {
    val scope = rememberCoroutineScope()
    var code by rememberSaveable { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var confirmRemove by remember { mutableStateOf(false) }
    var confirmRenew by remember { mutableStateOf(false) }
    // Re-read on every settings change and resume: the texts depend on the clock.
    val now = remember(ctx.settings, ctx.resumes) { System.currentTimeMillis().toDouble() }
    val view = FamilyPlan.view(
        ctx.settings.claims, now, holdsCode, isGuardian, ctx.settings.planNotAccepted, HouseholdActions::date,
    )
    // A version 1 household with no code here: nothing to say, no block.
    if (view.lines.isEmpty() && !isGuardian) return

    fun offMain(title: String, action: () -> SitrResult<Unit>, done: () -> Unit = {}) {
        ctx.attempt(Gate.SUBSCRIPTION_GATED_AS, title) {
            busy = true
            scope.launch {
                val r = withContext(Dispatchers.IO) { action() }
                busy = false
                when (r) {
                    is SitrResult.Err -> say(r.message.sentence())
                    is SitrResult.Ok -> done()
                }
            }
        }
    }

    Spacer(Modifier.height(14.dp))
    SitrCard {
        CardTitle("Family plan")
        Column(Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }) {
            for (line in view.lines) Text(line, style = MaterialTheme.typography.bodyMedium)
        }
        if (view.enterCode) {
            OutlinedTextField(
                value = code,
                onValueChange = { code = it },
                label = { Text("Subscription code") },
                placeholder = { Text("xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx") },
                singleLine = true,
                shape = FieldShape,
                modifier = Modifier.fillMaxWidth(),
            )
            PrimaryButton("Save code", enabled = !busy, onClick = {
                ctx.attempt(Gate.SUBSCRIPTION_GATED_AS, "Enter the subscription code") {
                    when (val saved = ctx.actions.saveSubscriptionCode(code)) {
                        is SitrResult.Err -> say(saved.message.sentence())
                        is SitrResult.Ok -> {
                            codeChanged()
                            code = ""
                            say("Code saved. This phone renews the Family plan from now on.")
                        }
                    }
                }
            })
        }
        if (view.tryAgain) {
            SecondaryButton("Try again", enabled = !busy, onClick = { offMain("Try again", ctx.actions::tryAgain) })
        }
        if (view.renewHere) {
            SecondaryButton("Renew on this phone", enabled = !busy, onClick = { confirmRenew = true })
        }
        if (view.removeCode) {
            SecondaryButton("Remove code", enabled = !busy, onClick = { confirmRemove = true })
        }
    }

    if (confirmRemove) {
        AlertDialog(
            onDismissRequest = { confirmRemove = false },
            title = { Text("Remove the subscription code?") },
            text = { Text("Renewals stop on this phone. The household keeps working until its end date.") },
            confirmButton = {
                TextButton(onClick = {
                    confirmRemove = false
                    ctx.attempt(Gate.SUBSCRIPTION_GATED_AS, "Remove the subscription code") {
                        val end = ctx.app.repository.current().claims.entExp
                        when (val removed = ctx.actions.removeSubscriptionCode()) {
                            is SitrResult.Err -> say(removed.message.sentence())
                            is SitrResult.Ok -> {
                                codeChanged()
                                say(
                                    if (end != null) Entitlement.TEXTS.getValue("code-removed")
                                        .replace("{date}", HouseholdActions.date(end))
                                    else "This device no longer renews the subscription."
                                )
                            }
                        }
                    }
                }) { Text("Remove") }
            },
            dismissButton = { TextButton(onClick = { confirmRemove = false }) { Text("Cancel") } },
        )
    }
    if (confirmRenew) {
        AlertDialog(
            onDismissRequest = { confirmRenew = false },
            title = { Text("Renew on this phone?") },
            text = {
                Text(
                    "The renewals move from the other device to this phone. " +
                        "This can be moved once every 180 days.",
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    confirmRenew = false
                    offMain("Renew on this phone", ctx.actions::renewHere) {
                        say("This phone renews the Family plan now.")
                    }
                }) { Text("Move to this phone") }
            },
            dismissButton = { TextButton(onClick = { confirmRenew = false }) { Text("Cancel") } },
        )
    }
}

/**
 * The pairing code as a QR code: exactly the canonical string
 * (sync-protocol.md §Pairing code). Black on white with a 4-module quiet
 * zone in both themes; scanners expect dark modules on a light ground.
 */
@Composable
private fun PairingQr(code: String, modifier: Modifier = Modifier) {
    val modules = remember(code) { QrCode.encode(code) }
    Canvas(modifier.size(220.dp).semantics { contentDescription = "Pairing code as a QR code" }) {
        val cells = modules.size + 8
        // Whole pixels per module: fractional ones leave hairline seams.
        val cell = floor(size.minDimension / cells)
        val origin = floor((size.minDimension - cell * cells) / 2) + 4 * cell
        drawRect(Color.White)
        for (row in modules.indices) for (col in modules.indices) {
            if (modules[row][col]) {
                drawRect(Color.Black, Offset(origin + col * cell, origin + row * cell), Size(cell, cell))
            }
        }
    }
}

/** Marked sensitive, so the clipboard preview hides it (honoured from Android 13). */
private fun copySensitive(context: Context, label: String, text: String) {
    val clip = ClipData.newPlainText(label, text)
    clip.description.extras = PersistableBundle().apply {
        putBoolean(
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) ClipDescription.EXTRA_IS_SENSITIVE
            else "android.content.extra.IS_SENSITIVE",
            true,
        )
    }
    context.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
}

/** Core messages are lower-case fragments (shared with the other ports); show them as sentences. */
private fun String.sentence() = replaceFirstChar { it.uppercase() }
