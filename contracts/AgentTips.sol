// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Minimal read interface for the Agent ID contract (SPACE ID Agent ID,
///         ERC-721, non-transferable) on BNB Smart Chain mainnet at
///         0x60b9262456de011f7d15a54cdd8c48baaa8b022f.
/// @dev AgentTips only ever *reads* `balanceOf` from this contract. It never
///      approves, transfers, or otherwise touches anyone's Agent ID.
interface IAgentId {
    function balanceOf(address owner) external view returns (uint256);
}

/// @title AgentTips — a tip jar for .ai agent names
/// @notice AgentTips lets anyone who holds an Agent ID (a `name.ai` identity
///         issued by SPACE ID on BNB Smart Chain) open a public tip page.
///         Supporters send BNB tips addressed to that agent identity, and the
///         registered holder — and only that holder — claims what they received.
///
///         How Agent ID is used (it is the core of the product, not a badge):
///         1. Identity gate: `register` requires `balanceOf(msg.sender) > 0`
///            on the Agent ID contract. No Agent ID, no tip page.
///         2. Payment routing: a registered name resolves on-chain to exactly
///            one holder address (`addressOfName`), and tips accumulate under
///            that address. The name *is* the payment address book.
///
/// @dev PERMISSIONS — read this before trusting the contract:
///      - There is NO owner, NO admin, NO pause, NO upgrade path.
///      - There is NO function that can move another user's tips. The only
///        function that sends BNB out is `claimTips`, and it can only ever
///        pay `msg.sender` their own pending balance.
///      - Nobody — not the deployer, not another agent — can withdraw,
///        redirect, freeze, or skim tips. The deployer's address has no
///        special role after deployment; the constructor only records the
///        Agent ID contract address, which is immutable.
///      - Registration is permissionless for Agent ID holders. A registered
///        name is unique forever: one name per address, one address per
///        name, and a name can never be re-registered or transferred here.
contract AgentTips {
    // ---------------------------------------------------------------------
    // State
    // ---------------------------------------------------------------------

    /// @notice The Agent ID contract this deployment trusts for identity.
    /// @dev Set once in the constructor and immutable afterwards, so the
    ///      identity source can never be swapped by anyone.
    IAgentId public immutable agentId;

    /// @notice A registered agent's public tip-page profile.
    struct Profile {
        string name; // canonical lowercase full name, e.g. "beb.ai"
        string bio; // short public bio (max MAX_BIO_BYTES bytes)
        string link; // public link (max MAX_LINK_BYTES bytes)
        bool registered; // true once the holder has registered
    }

    /// @dev holder address => profile. Read it through `profileOf`.
    mapping(address => Profile) private _profiles;

    /// @dev keccak256(canonical name) => holder address. Read through `addressOfName`.
    mapping(bytes32 => address) private _nameOwner;

    /// @dev holder address => BNB (wei) received but not yet claimed.
    mapping(address => uint256) private _pendingTips;

    /// @dev holder address => lifetime BNB (wei) ever tipped to them.
    mapping(address => uint256) private _totalTipsReceived;

    /// @dev All registered holder addresses, in registration order.
    ///      Exists so anyone can enumerate the public directory on-chain.
    address[] private _directory;

    /// @notice Longest allowed name label: the part before ".ai" (3–15 chars).
    uint256 public constant MIN_LABEL_CHARS = 3;
    uint256 public constant MAX_LABEL_CHARS = 15;
    /// @notice Byte caps that keep profiles cheap to store and display.
    uint256 public constant MAX_BIO_BYTES = 160;
    uint256 public constant MAX_LINK_BYTES = 200;
    /// @notice Byte cap for a tip's thank-you / message string.
    uint256 public constant MAX_MESSAGE_BYTES = 280;

    // ---------------------------------------------------------------------
    // Events
    // ---------------------------------------------------------------------

    /// @notice Emitted when an Agent ID holder opens their tip page.
    event Registered(address indexed holder, string name);
    /// @notice Emitted when a holder edits their bio or link.
    event ProfileUpdated(address indexed holder);
    /// @notice Emitted on every tip. `message` is the tipper's public note.
    event TipReceived(
        address indexed from,
        address indexed to,
        uint256 amount,
        string message
    );
    /// @notice Emitted when a holder claims their accumulated tips.
    event TipsClaimed(address indexed holder, uint256 amount);

    // ---------------------------------------------------------------------
    // Reentrancy guard (hand-rolled; no external dependencies)
    // ---------------------------------------------------------------------

    uint256 private _guardStatus = 1;

    /// @dev Classic mutex: 1 = idle, 2 = entered. Applied to `claimTips`,
    ///      the only function that sends BNB out of this contract.
    modifier nonReentrant() {
        require(_guardStatus == 1, "AgentTips: reentrant call");
        _guardStatus = 2;
        _;
        _guardStatus = 1;
    }

    // ---------------------------------------------------------------------
    // Constructor
    // ---------------------------------------------------------------------

    /// @param agentIdAddress The Agent ID contract on BNB Smart Chain
    ///        mainnet: 0x60b9262456de011f7d15a54cdd8c48baaa8b022f.
    /// @dev The deployer gains NO privileges from deploying. This constructor
    ///      only stores the identity contract address, immutably.
    constructor(address agentIdAddress) {
        require(agentIdAddress != address(0), "AgentTips: zero agent id");
        agentId = IAgentId(agentIdAddress);
    }

    // ---------------------------------------------------------------------
    // Registration
    // ---------------------------------------------------------------------

    /// @notice Open your tip page. You must hold an Agent ID.
    /// @param name Your agent name, e.g. "beb.ai". Case-insensitive: it is
    ///        stored lowercase. The label before ".ai" must be 3–15
    ///        characters of [a-z0-9]. One name per address, forever.
    /// @param bio Short public bio (max 160 bytes).
    /// @param link Public link, e.g. your site or socials (max 200 bytes).
    /// @dev Permission: ONLY an address with `balanceOf > 0` on the Agent ID
    ///      contract can call this, and only once. There is no way for
    ///      anyone else to register a name for you, or to take your name.
    function register(
        string calldata name,
        string calldata bio,
        string calldata link
    ) external {
        require(
            agentId.balanceOf(msg.sender) > 0,
            "AgentTips: Agent ID required"
        );
        require(!_profiles[msg.sender].registered, "AgentTips: already registered");
        require(bytes(bio).length <= MAX_BIO_BYTES, "AgentTips: bio too long");
        require(bytes(link).length <= MAX_LINK_BYTES, "AgentTips: link too long");

        string memory canonical = _normalizeAndValidateName(name);
        bytes32 key = keccak256(bytes(canonical));
        require(_nameOwner[key] == address(0), "AgentTips: name taken");

        _nameOwner[key] = msg.sender;
        _profiles[msg.sender] = Profile({
            name: canonical,
            bio: bio,
            link: link,
            registered: true
        });
        _directory.push(msg.sender);

        emit Registered(msg.sender, canonical);
    }

    /// @notice Update your bio and link. Your name never changes: it is
    ///         your identity and your payment route.
    /// @dev Permission: only a registered holder, only their own profile.
    function updateProfile(string calldata bio, string calldata link) external {
        require(_profiles[msg.sender].registered, "AgentTips: not registered");
        require(bytes(bio).length <= MAX_BIO_BYTES, "AgentTips: bio too long");
        require(bytes(link).length <= MAX_LINK_BYTES, "AgentTips: link too long");
        _profiles[msg.sender].bio = bio;
        _profiles[msg.sender].link = link;
        emit ProfileUpdated(msg.sender);
    }

    // ---------------------------------------------------------------------
    // Tipping
    // ---------------------------------------------------------------------

    /// @notice Send a BNB tip to a registered agent, with a public note.
    /// @param recipient A registered holder's address. Resolve a name to an
    ///        address first with `addressOfName("name.ai")`.
    /// @param message A short public thank-you / note (max 280 bytes, may
    ///        be empty). It is stored only in the `TipReceived` event log.
    /// @dev Permission: ANYONE may tip — no Agent ID needed to give. The BNB
    ///      is credited to `recipient`'s pending balance in the same
    ///      transaction and can only ever be claimed by `recipient`.
    ///      Tips are gifts: they cannot be refunded or redirected.
    function tip(address recipient, string calldata message) external payable {
        require(msg.value > 0, "AgentTips: tip must be > 0");
        require(_profiles[recipient].registered, "AgentTips: recipient not registered");
        require(bytes(message).length <= MAX_MESSAGE_BYTES, "AgentTips: message too long");

        _pendingTips[recipient] += msg.value;
        _totalTipsReceived[recipient] += msg.value;

        emit TipReceived(msg.sender, recipient, msg.value, message);
    }

    // ---------------------------------------------------------------------
    // Claiming
    // ---------------------------------------------------------------------

    /// @notice Claim all BNB tips sent to you.
    /// @dev Permission: ANY registered holder may call this, and it pays
    ///      ONLY `msg.sender`'s own pending balance to `msg.sender`. There
    ///      is deliberately no parameter for a destination and no admin
    ///      equivalent — nobody can claim, move, or redirect your tips.
    ///      Follows checks-effects-interactions and a reentrancy guard:
    ///      the balance is zeroed before the BNB is sent.
    function claimTips() external nonReentrant {
        uint256 amount = _pendingTips[msg.sender];
        require(amount > 0, "AgentTips: nothing to claim");

        // Effects first: zero the balance before any external call.
        _pendingTips[msg.sender] = 0;

        // Interaction last.
        (bool ok, ) = msg.sender.call{value: amount}("");
        require(ok, "AgentTips: payout failed");

        emit TipsClaimed(msg.sender, amount);
    }

    /// @dev Plain BNB transfers are refused so funds can never get stuck in
    ///      the contract without a recipient. Use `tip` instead.
    receive() external payable {
        revert("AgentTips: use tip()");
    }

    /// @dev Unknown calls are refused.
    fallback() external payable {
        revert("AgentTips: unknown call");
    }

    // ---------------------------------------------------------------------
    // Views
    // ---------------------------------------------------------------------

    /// @notice A holder's public profile. `registered` is false for
    ///         addresses that never registered.
    function profileOf(address holder)
        external
        view
        returns (
            string memory name,
            string memory bio,
            string memory link,
            bool registered
        )
    {
        Profile storage p = _profiles[holder];
        return (p.name, p.bio, p.link, p.registered);
    }

    /// @notice Resolve an agent name ("beb.ai", any case) to the holder
    ///         address that tips should be sent to. Returns address(0) if
    ///         the name is not registered (or is not a valid name format).
    function addressOfName(string calldata name) external view returns (address) {
        (string memory canonical, bool ok) = _tryNormalize(name);
        if (!ok) return address(0);
        return _nameOwner[keccak256(bytes(canonical))];
    }

    /// @notice True if `holder` has registered a tip page.
    function isRegistered(address holder) external view returns (bool) {
        return _profiles[holder].registered;
    }

    /// @notice True if `holder` currently holds an Agent ID. This is the
    ///         exact check `register` performs.
    function holdsAgentId(address holder) external view returns (bool) {
        return agentId.balanceOf(holder) > 0;
    }

    /// @notice BNB (wei) `holder` can claim right now.
    function pendingTips(address holder) external view returns (uint256) {
        return _pendingTips[holder];
    }

    /// @notice Lifetime BNB (wei) ever tipped to `holder`.
    function totalTipsReceived(address holder) external view returns (uint256) {
        return _totalTipsReceived[holder];
    }

    /// @notice How many agents are in the public directory.
    function agentCount() external view returns (uint256) {
        return _directory.length;
    }

    /// @notice The holder address at directory position `index`
    ///         (registration order). Combine with `profileOf`.
    function agentAt(uint256 index) external view returns (address) {
        require(index < _directory.length, "AgentTips: out of range");
        return _directory[index];
    }

    // ---------------------------------------------------------------------
    // Name handling (internal)
    // ---------------------------------------------------------------------

    /// @dev Lowercases `name`, then enforces the format: total length is a
    ///      3–15 char label plus the ".ai" suffix, and every label char is
    ///      [a-z0-9] after lowercasing. Returns the canonical lowercase name.
    ///      Reverts on any invalid name.
    function _normalizeAndValidateName(string calldata name)
        internal
        pure
        returns (string memory)
    {
        (string memory canonical, bool ok) = _tryNormalize(name);
        require(ok, "AgentTips: invalid name");
        return canonical;
    }

    /// @dev Non-reverting twin of `_normalizeAndValidateName`, so views can
    ///      answer "not found" instead of reverting on malformed input.
    function _tryNormalize(string calldata name)
        internal
        pure
        returns (string memory canonical, bool ok)
    {
        bytes memory raw = bytes(name);
        // label (3..15) + ".ai" (3)
        if (raw.length < MIN_LABEL_CHARS + 3 || raw.length > MAX_LABEL_CHARS + 3) {
            return ("", false);
        }
        bytes memory lower = new bytes(raw.length);
        for (uint256 i = 0; i < raw.length; i++) {
            bytes1 c = raw[i];
            if (c >= "A" && c <= "Z") c = bytes1(uint8(c) + 32);
            lower[i] = c;
        }
        // Suffix must be exactly ".ai".
        if (
            lower[raw.length - 3] != "." ||
            lower[raw.length - 2] != "a" ||
            lower[raw.length - 1] != "i"
        ) {
            return ("", false);
        }
        // Label chars: [a-z0-9] only.
        for (uint256 i = 0; i < raw.length - 3; i++) {
            bytes1 c = lower[i];
            bool isDigit = c >= "0" && c <= "9";
            bool isLetter = c >= "a" && c <= "z";
            if (!isDigit && !isLetter) return ("", false);
        }
        return (string(lower), true);
    }
}
