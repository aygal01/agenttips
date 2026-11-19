// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice TEST ONLY — a minimal stand-in for the SPACE ID Agent ID ERC-721.
/// @dev Not deployed anywhere near production. It implements just enough of
///      ERC-721 for AgentTips' `balanceOf` gate: anyone can be minted an ID
///      in tests, IDs are non-transferable (transfers simply don't exist),
///      mirroring the real Agent ID's non-transferable nature.
contract MockAgentId {
    string public constant name = "Mock Agent ID";
    string public constant symbol = "AI";

    mapping(address => uint256) private _balances;
    mapping(uint256 => address) private _owners;
    uint256 private _nextId = 1;

    event Transfer(address indexed from, address indexed to, uint256 indexed tokenId);

    /// @notice Test helper: give `to` an Agent ID.
    function mint(address to) external returns (uint256 tokenId) {
        require(to != address(0), "MockAgentId: zero address");
        tokenId = _nextId++;
        _owners[tokenId] = to;
        _balances[to] += 1;
        emit Transfer(address(0), to, tokenId);
    }

    function balanceOf(address owner) external view returns (uint256) {
        require(owner != address(0), "MockAgentId: zero address");
        return _balances[owner];
    }

    function ownerOf(uint256 tokenId) external view returns (address) {
        address owner = _owners[tokenId];
        require(owner != address(0), "MockAgentId: nonexistent token");
        return owner;
    }
}
